#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <mach-o/dyld.h>
#import <mach-o/loader.h>
#import <mach-o/nlist.h>
#import <dlfcn.h>

// 全域狀態與配置變數
static NSString *gTargetDir = nil;     // 目標遊戲資料夾絕對路徑（無參數啟動時為 nil）
static NSString *gRealDocs = nil;      // 真實的 iOS Documents 根目錄路徑
static BOOL gHooked = NO;              // 防止重複 Hook AppController
static BOOL gAutoTapped = NO;          // 防止重複觸發自動點擊
static UITouch *gFakeTouch = nil;      // 虛擬觸控物件標記
static CGPoint gFakePoint = {0, 0};    // 虛擬觸控目標像素座標

// 外部配置參數（具備預設值，無 xp3launcher.txt 時直接使用預設值）
static CGFloat gTapX = 0.105;
static CGFloat gTapY = 0.432;
static double gDelay = 0.7;
static NSArray<NSString *> *gBootNames = nil;
static BOOL gDebug = NO;

// 偵錯日誌輸出至 Documents/xp3_debug.log（僅在 debug=1 / true / yes / on 時寫入）
static void WriteLog(NSString *fmt, ...) {
    if (!gDebug || !gRealDocs) return;
    va_list args;
    va_start(args, fmt);
    NSString *msg = [[NSString alloc] initWithFormat:fmt arguments:args];
    va_end(args);
    
    static NSDateFormatter *df = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        df = [[NSDateFormatter alloc] init];
        df.dateFormat = @"yyyy-MM-dd HH:mm:ss.SSS";
    });
    
    NSString *line = [NSString stringWithFormat:@"[%@] %@\n", [df stringFromDate:[NSDate date]], msg];
    NSString *logPath = [gRealDocs stringByAppendingPathComponent:@"xp3_debug.log"];
    NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:logPath];
    if (!fh) {
        [line writeToFile:logPath atomically:YES encoding:NSUTF8StringEncoding error:nil];
    } else {
        [fh seekToEndOfFile];
        [fh writeData:[line dataUsingEncoding:NSUTF8StringEncoding]];
        [fh closeFile];
    }
}

// 讀取 Documents/xp3launcher.txt 配置（若檔案不存在或部分參數未填，則保留預設值）
static void LoadConfig(void) {
    gTapX = 0.105;
    gTapY = 0.432;
    gDelay = 0.7;
    gBootNames = @[@"data.xp3", @"运行游戏.xp3"];
    gDebug = NO;
    
    if (!gRealDocs) return;
    NSString *cfgPath = [gRealDocs stringByAppendingPathComponent:@"xp3launcher.txt"];
    NSString *content = [NSString stringWithContentsOfFile:cfgPath encoding:NSUTF8StringEncoding error:nil];
    if (!content) return;
    
    NSArray<NSString *> *lines = [content componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]];
    for (NSString *rawLine in lines) {
        NSString *line = [rawLine stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (line.length == 0 || [line hasPrefix:@"#"] || [line hasPrefix:@"//"]) continue;
        
        NSRange eqRange = [line rangeOfString:@"="];
        if (eqRange.location == NSNotFound) continue;
        
        NSString *key = [[line substringToIndex:eqRange.location] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]].lowercaseString;
        NSString *val = [[line substringFromIndex:eqRange.location + 1] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        if (val.length == 0) continue;
        
        if ([key isEqualToString:@"tap_x"]) {
            gTapX = [val doubleValue];
        } else if ([key isEqualToString:@"tap_y"]) {
            gTapY = [val doubleValue];
        } else if ([key isEqualToString:@"delay"]) {
            gDelay = [val doubleValue];
        } else if ([key isEqualToString:@"boot"]) {
            NSMutableArray<NSString *> *names = [NSMutableArray array];
            for (NSString *part in [val componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceCharacterSet]]) {
                if (part.length > 0) [names addObject:part];
            }
            if (names.count > 0) gBootNames = [names copy];
        } else if ([key isEqualToString:@"debug"]) {
            NSString *lower = val.lowercaseString;
            gDebug = ([lower isEqualToString:@"1"] || [lower isEqualToString:@"true"] || [lower isEqualToString:@"yes"] || [lower isEqualToString:@"on"]);
        }
    }
    
    WriteLog(@"Config loaded: tap_x=%.3f, tap_y=%.3f, delay=%.2f, boot=[%@], debug=%d",
             gTapX, gTapY, gDelay, [gBootNames componentsJoinedByString:@", "], gDebug);
}

// 動態替換 Mach-O 映像檔中的 C 函式指標（輕量級 fishhook 實作）
static void RebindSymbol(const struct mach_header_64 *mh, uintptr_t slide, const char *sym, void *rep, void **orig) {
    const struct load_command *cmd = (const void *)((uintptr_t)mh + sizeof(*mh));
    const struct symtab_command *st = NULL;
    const struct dysymtab_command *dst = NULL;
    const struct segment_command_64 *le = NULL;
    
    for (uint32_t i = 0; i < mh->ncmds; i++, cmd = (const void *)((uintptr_t)cmd + cmd->cmdsize)) {
        if (cmd->cmd == LC_SYMTAB) st = (const void *)cmd;
        else if (cmd->cmd == LC_DYSYMTAB) dst = (const void *)cmd;
        else if (cmd->cmd == LC_SEGMENT_64 && !strcmp(((const struct segment_command_64 *)cmd)->segname, "__LINKEDIT")) le = (const void *)cmd;
    }
    if (!st || !dst || !le) return;
    
    uintptr_t base = slide + le->vmaddr - le->fileoff;
    const struct nlist_64 *syms = (const void *)(base + st->symoff);
    const char *strs = (const char *)(base + st->stroff);
    const uint32_t *isyms = (const void *)(base + dst->indirectsymoff);
    
    cmd = (const void *)((uintptr_t)mh + sizeof(*mh));
    for (uint32_t i = 0; i < mh->ncmds; i++, cmd = (const void *)((uintptr_t)cmd + cmd->cmdsize)) {
        if (cmd->cmd != LC_SEGMENT_64) continue;
        const struct segment_command_64 *seg = (const void *)cmd;
        if (strcmp(seg->segname, "__DATA") && strcmp(seg->segname, "__DATA_CONST")) continue;
        
        const struct section_64 *sects = (const void *)((uintptr_t)seg + sizeof(*seg));
        for (uint32_t j = 0; j < seg->nsects; j++) {
            uint8_t t = sects[j].flags & SECTION_TYPE;
            if (t != S_LAZY_SYMBOL_POINTERS && t != S_NON_LAZY_SYMBOL_POINTERS) continue;
            
            void **ptrs = (void **)(slide + sects[j].addr);
            for (uint32_t k = 0; k < sects[j].size / sizeof(void *); k++) {
                uint32_t idx = isyms[sects[j].reserved1 + k];
                if (idx == INDIRECT_SYMBOL_ABS || idx == INDIRECT_SYMBOL_LOCAL) continue;
                const char *n = strs + syms[idx].n_un.n_strx;
                if (n && (!strcmp(n + 1, sym) || !strcmp(n, sym))) {
                    if (orig && !*orig) *orig = ptrs[k];
                    ptrs[k] = rep;
                }
            }
        }
    }
}

// 1. 攔截系統目錄查詢：有指定遊戲時，直接將該遊戲資料夾偽裝成 Documents 根目錄（同時實現存檔隔離）
static NSArray *(*orig_SearchPath)(NSSearchPathDirectory, NSSearchPathDomainMask, BOOL);
static NSArray *hook_SearchPath(NSSearchPathDirectory dir, NSSearchPathDomainMask mask, BOOL tilde) {
    if (dir == NSDocumentDirectory && gTargetDir) return @[gTargetDir];
    return orig_SearchPath ? orig_SearchPath(dir, mask, tilde) : @[];
}

// 2. 攔截檔案存在檢查：若引擎查詢 data.xp3 且不存在，自動映射至 boot 列表中的實際主封包（如 运行游戏.xp3）
static BOOL (*orig_FileExists)(id, SEL, NSString *);
static BOOL hook_FileExists(id self, SEL _cmd, NSString *path) {
    if (gTargetDir && path && [path.lastPathComponent.lowercaseString isEqualToString:@"data.xp3"]) {
        if (!orig_FileExists(self, _cmd, path)) {
            NSString *parentDir = [path stringByDeletingLastPathComponent];
            for (NSString *bootName in gBootNames) {
                NSString *altPath = [parentDir stringByAppendingPathComponent:bootName];
                if (orig_FileExists(self, _cmd, altPath)) {
                    WriteLog(@"fileExistsAtPath redirected: %@ -> %@", path.lastPathComponent, bootName);
                    return YES;
                }
            }
        }
    }
    return orig_FileExists(self, _cmd, path);
}

static BOOL (*orig_FileExistsIsDir)(id, SEL, NSString *, BOOL *);
static BOOL hook_FileExistsIsDir(id self, SEL _cmd, NSString *path, BOOL *isDir) {
    if (gTargetDir && path && [path.lastPathComponent.lowercaseString isEqualToString:@"data.xp3"]) {
        if (!orig_FileExistsIsDir(self, _cmd, path, isDir)) {
            NSString *parentDir = [path stringByDeletingLastPathComponent];
            for (NSString *bootName in gBootNames) {
                NSString *altPath = [parentDir stringByAppendingPathComponent:bootName];
                if (orig_FileExistsIsDir(self, _cmd, altPath, isDir)) {
                    WriteLog(@"fileExistsAtPath:isDirectory redirected: %@ -> %@", path.lastPathComponent, bootName);
                    return YES;
                }
            }
        }
    }
    return orig_FileExistsIsDir(self, _cmd, path, isDir);
}

// 3. 攔截底層 C 檔案開啟函式：當引擎實際讀取虛擬的 data.xp3 時，動態重定向至 boot 配置中的真實檔案
static NSString *ResolveBootPath(const char *cPath) {
    if (!gTargetDir || !cPath) return nil;
    NSString *path = [NSString stringWithUTF8String:cPath];
    if (!path || ![path.lastPathComponent.lowercaseString isEqualToString:@"data.xp3"]) return nil;
    
    NSFileManager *fm = [NSFileManager defaultManager];
    if (orig_FileExists ? orig_FileExists(fm, @selector(fileExistsAtPath:), path) : [fm fileExistsAtPath:path]) {
        return nil;
    }
    
    NSString *parentDir = [path stringByDeletingLastPathComponent];
    for (NSString *bootName in gBootNames) {
        NSString *altPath = [parentDir stringByAppendingPathComponent:bootName];
        BOOL exists = orig_FileExists ? orig_FileExists(fm, @selector(fileExistsAtPath:), altPath) : [fm fileExistsAtPath:altPath];
        if (exists) return altPath;
    }
    return nil;
}

static FILE *(*orig_fopen)(const char *, const char *);
static FILE *hook_fopen(const char *path, const char *mode) {
    NSString *alt = ResolveBootPath(path);
    if (alt) WriteLog(@"fopen redirected: %s -> %@", path, alt.lastPathComponent);
    return orig_fopen(alt ? alt.UTF8String : path, mode);
}

static int (*orig_open)(const char *, int, ...);
static int hook_open(const char *path, int oflag, ...) {
    mode_t mode = 0;
    if (oflag & O_CREAT) {
        va_list ap;
        va_start(ap, oflag);
        mode = (mode_t)va_arg(ap, int);
        va_end(ap);
    }
    NSString *alt = ResolveBootPath(path);
    if (alt) WriteLog(@"open redirected: %s -> %@", path, alt.lastPathComponent);
    const char *target = alt ? alt.UTF8String : path;
    return (oflag & O_CREAT) ? orig_open(target, oflag, mode) : orig_open(target, oflag);
}

// 4. 攔截 UITouch 座標回傳：僅針對虛擬觸控物件回傳目標啟動按鈕座標
static CGPoint (*orig_LocationInView)(id, SEL, UIView *);
static CGPoint hook_LocationInView(id self, SEL _cmd, UIView *view) {
    return (self == gFakeTouch) ? gFakePoint : orig_LocationInView(self, _cmd, view);
}

static CGPoint (*orig_PrevLocationInView)(id, SEL, UIView *);
static CGPoint hook_PrevLocationInView(id self, SEL _cmd, UIView *view) {
    return (self == gFakeTouch) ? gFakePoint : orig_PrevLocationInView(self, _cmd, view);
}

// 5. 攔截 UIWindow sendEvent:：在 debug=1 時記錄所有真實手指點擊畫布的像素與比例座標
static void (*orig_SendEvent)(id, SEL, UIEvent *);
static void hook_SendEvent(UIWindow *self, SEL _cmd, UIEvent *event) {
    if (gDebug && event.type == UIEventTypeTouches) {
        for (UITouch *touch in [event allTouches]) {
            if (touch == gFakeTouch) continue;
            if (touch.phase == UITouchPhaseBegan || touch.phase == UITouchPhaseEnded) {
                UIView *targetView = self.rootViewController.view ?: self;
                CGPoint pt = orig_LocationInView ? orig_LocationInView(touch, @selector(locationInView:), targetView) : [touch locationInView:targetView];
                CGFloat w = targetView.bounds.size.width;
                CGFloat h = targetView.bounds.size.height;
                if (w > 0 && h > 0) {
                    NSString *phaseStr = (touch.phase == UITouchPhaseBegan) ? @"Began" : @"Ended";
                    WriteLog(@"[Touch %@] pixel=(%.1f, %.1f) | ratio: tap_x=%.3f, tap_y=%.3f (screen=%.0fx%.0f, view=%@)",
                             phaseStr, pt.x, pt.y, pt.x / w, pt.y / h, w, h, NSStringFromClass([touch.view class]));
                }
            }
        }
    }
    if (orig_SendEvent) orig_SendEvent(self, _cmd, event);
}

// 6. 監聽 OpenGL 畫布排版：當畫面完成橫屏旋轉後，依配置參數自動模擬點擊「啟動」按鈕
static void (*orig_LayoutSubviews)(id, SEL);
static void hook_LayoutSubviews(UIView *self, SEL _cmd) {
    if (orig_LayoutSubviews) orig_LayoutSubviews(self, _cmd);
    
    if (gTargetDir && !gAutoTapped && self.window && self.bounds.size.width > self.bounds.size.height) {
        gAutoTapped = YES;
        WriteLog(@"CCEAGLView landscape ready (%.0fx%.0f), scheduling tap in %.2fs",
                 self.bounds.size.width, self.bounds.size.height, gDelay);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(gDelay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            gFakePoint = CGPointMake(self.bounds.size.width * gTapX, self.bounds.size.height * gTapY);
            WriteLog(@"Auto tap triggered at pixel (%.1f, %.1f) [ratio: %.3f, %.3f]",
                     gFakePoint.x, gFakePoint.y, gTapX, gTapY);
            gFakeTouch = [[UITouch alloc] init];
            NSSet *touches = [NSSet setWithObject:gFakeTouch];
            
            [self touchesBegan:touches withEvent:nil];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [self touchesEnded:touches withEvent:nil];
                gFakeTouch = nil;
                WriteLog(@"Auto tap completed");
            });
        });
    }
}

// 7. 解析 URL 參數 (xp3player://launch?game=<資料夾名稱>)
static void HandleURL(NSURL *url) {
    if (!url || ![url.scheme.lowercaseString isEqualToString:@"xp3player"]) return;
    LoadConfig();
    WriteLog(@"HandleURL received: %@", url.absoluteString);
    for (NSURLQueryItem *item in [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO].queryItems) {
        if ([item.name isEqualToString:@"game"] && item.value.length > 0) {
            NSString *dir = [gRealDocs stringByAppendingPathComponent:item.value];
            NSFileManager *fm = [NSFileManager defaultManager];
            if ([fm fileExistsAtPath:dir]) {
                gTargetDir = dir;
                WriteLog(@"Target game directory set: %@", gTargetDir);
            } else {
                WriteLog(@"Target game directory NOT found: %@", dir);
            }
            break;
        }
    }
}

static BOOL (*orig_Launch)(id, SEL, UIApplication *, NSDictionary *);
static BOOL hook_Launch(id self, SEL _cmd, UIApplication *app, NSDictionary *opts) {
    HandleURL(opts[UIApplicationLaunchOptionsURLKey]);
    return orig_Launch ? orig_Launch(self, _cmd, app, opts) : YES;
}

static BOOL (*orig_Open)(id, SEL, UIApplication *, NSURL *, NSDictionary *);
static BOOL hook_Open(id self, SEL _cmd, UIApplication *app, NSURL *url, NSDictionary *opts) {
    HandleURL(url);
    return orig_Open ? orig_Open(self, _cmd, app, url, opts) : YES;
}

// 8. 監聽動態庫載入：待客體主執行檔 (Kirikiroid2) 載入後再進行符號替換與方法 Hook
static void OnImageAdded(const struct mach_header *mh, intptr_t slide) {
    Dl_info info;
    if (!dladdr(mh, &info) || !info.dli_fname || strstr(info.dli_fname, "XP3Launcher.dylib")) return;
    
    if (strstr(info.dli_fname, "Kirikiroid2") || strstr(info.dli_fname, "XP3Player")) {
        WriteLog(@"Target image loaded: %s", info.dli_fname);
        RebindSymbol((const void *)mh, slide, "NSSearchPathForDirectoriesInDomains", (void *)hook_SearchPath, (void **)&orig_SearchPath);
        RebindSymbol((const void *)mh, slide, "fopen", (void *)hook_fopen, (void **)&orig_fopen);
        RebindSymbol((const void *)mh, slide, "open", (void *)hook_open, (void **)&orig_open);
        
        Class cls = objc_getClass("AppController");
        if (cls && !gHooked) {
            gHooked = YES;
            Method m1 = class_getInstanceMethod(cls, @selector(application:didFinishLaunchingWithOptions:));
            if (m1) { orig_Launch = (void *)method_getImplementation(m1); method_setImplementation(m1, (IMP)hook_Launch); }
            
            Method m2 = class_getInstanceMethod(cls, @selector(application:openURL:options:));
            if (m2) { orig_Open = (void *)method_getImplementation(m2); method_setImplementation(m2, (IMP)hook_Open); }
            else class_addMethod(cls, @selector(application:openURL:options:), (IMP)hook_Open, "B@:@@@");
            
            Class fmCls = [NSFileManager class];
            Method mExists = class_getInstanceMethod(fmCls, @selector(fileExistsAtPath:));
            if (mExists) { orig_FileExists = (void *)method_getImplementation(mExists); method_setImplementation(mExists, (IMP)hook_FileExists); }
            
            Method mExistsDir = class_getInstanceMethod(fmCls, @selector(fileExistsAtPath:isDirectory:));
            if (mExistsDir) { orig_FileExistsIsDir = (void *)method_getImplementation(mExistsDir); method_setImplementation(mExistsDir, (IMP)hook_FileExistsIsDir); }
            
            Class glCls = objc_getClass("CCEAGLView");
            Method mLayout = class_getInstanceMethod(glCls, @selector(layoutSubviews));
            if (mLayout) { orig_LayoutSubviews = (void *)method_getImplementation(mLayout); method_setImplementation(mLayout, (IMP)hook_LayoutSubviews); }
            
            Class touchCls = [UITouch class];
            Method mLoc = class_getInstanceMethod(touchCls, @selector(locationInView:));
            if (mLoc) { orig_LocationInView = (void *)method_getImplementation(mLoc); method_setImplementation(mLoc, (IMP)hook_LocationInView); }
            
            Method mPrev = class_getInstanceMethod(touchCls, @selector(previousLocationInView:));
            if (mPrev) { orig_PrevLocationInView = (void *)method_getImplementation(mPrev); method_setImplementation(mPrev, (IMP)hook_PrevLocationInView); }
            
            Class winCls = [UIWindow class];
            Method mSend = class_getInstanceMethod(winCls, @selector(sendEvent:));
            if (mSend) { orig_SendEvent = (void *)method_getImplementation(mSend); method_setImplementation(mSend, (IMP)hook_SendEvent); }
            
            WriteLog(@"All Objective-C hooks installed successfully");
        }
    }
}

__attribute__((constructor)) static void Init(void) {
    gRealDocs = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) firstObject];
    LoadConfig();
    WriteLog(@"XP3Launcher dylib initialized, gRealDocs=%@", gRealDocs);
    _dyld_register_func_for_add_image(OnImageAdded);
}
