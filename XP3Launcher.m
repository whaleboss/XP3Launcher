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

// 讀取 Documents/xp3launcher.txt 配置（若檔案不存在或部分參數未填，則保留預設值）
static void LoadConfig(void) {
    gTapX = 0.105;
    gTapY = 0.432;
    gDelay = 0.7;
    gBootNames = @[@"data.xp3 运行游戏.xp3"];
    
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
        }
    }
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
                if (orig_FileExists(self, _cmd, altPath)) return YES;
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
                if (orig_FileExistsIsDir(self, _cmd, altPath, isDir)) return YES;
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
    const char *target = alt ? alt.UTF8String : path;
    return (oflag & O_CREAT) ? orig_open(target, oflag, mode) : orig_open(target, oflag);
}

// 4. 攔截 UITouch 座標回傳：僅針對虛擬觸控物件回傳目標啟動按鈕座標，避開私有 API 閃退風險
static CGPoint (*orig_LocationInView)(id, SEL, UIView *);
static CGPoint hook_LocationInView(id self, SEL _cmd, UIView *view) {
    return (self == gFakeTouch) ? gFakePoint : orig_LocationInView(self, _cmd, view);
}

static CGPoint (*orig_PrevLocationInView)(id, SEL, UIView *);
static CGPoint hook_PrevLocationInView(id self, SEL _cmd, UIView *view) {
    return (self == gFakeTouch) ? gFakePoint : orig_PrevLocationInView(self, _cmd, view);
}

// 5. 監聽 OpenGL 畫布排版：當畫面完成橫屏旋轉後，依配置參數自動模擬點擊「啟動」按鈕
static void (*orig_LayoutSubviews)(id, SEL);
static void hook_LayoutSubviews(UIView *self, SEL _cmd) {
    if (orig_LayoutSubviews) orig_LayoutSubviews(self, _cmd);
    
    if (gTargetDir && !gAutoTapped && self.window && self.bounds.size.width > self.bounds.size.height) {
        gAutoTapped = YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(gDelay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            gFakePoint = CGPointMake(self.bounds.size.width * gTapX, self.bounds.size.height * gTapY);
            gFakeTouch = [[UITouch alloc] init];
            NSSet *touches = [NSSet setWithObject:gFakeTouch];
            
            [self touchesBegan:touches withEvent:nil];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [self touchesEnded:touches withEvent:nil];
                gFakeTouch = nil;
            });
        });
    }
}

// 6. 解析 URL 參數 (xp3player://launch?game=<資料夾名稱>)
static void HandleURL(NSURL *url) {
    if (!url || ![url.scheme.lowercaseString isEqualToString:@"xp3player"]) return;
    LoadConfig();
    for (NSURLQueryItem *item in [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO].queryItems) {
        if ([item.name isEqualToString:@"game"] && item.value.length > 0) {
            NSString *dir = [gRealDocs stringByAppendingPathComponent:item.value];
            NSFileManager *fm = [NSFileManager defaultManager];
            if ([fm fileExistsAtPath:dir]) {
                gTargetDir = dir;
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

// 7. 監聽動態庫載入：待客體主執行檔 (Kirikiroid2) 載入後再進行符號替換與方法 Hook
static void OnImageAdded(const struct mach_header *mh, intptr_t slide) {
    Dl_info info;
    if (!dladdr(mh, &info) || !info.dli_fname || strstr(info.dli_fname, "XP3Launcher.dylib")) return;
    
    if (strstr(info.dli_fname, "Kirikiroid2") || strstr(info.dli_fname, "XP3Player")) {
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
        }
    }
}

__attribute__((constructor)) static void Init(void) {
    gRealDocs = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) firstObject];
    LoadConfig();
    _dyld_register_func_for_add_image(OnImageAdded);
}
