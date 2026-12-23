// SplitCore - native helper for the Dumpster Gang split-screen mod.
//
// 1. "Who is asking?" The game's Blueprints call GetPlayerController(0) / GetPlayerPawn(0) everywhere to
//    mean "the local player". With several local players that is always player 1. We swap the native
//    function pointers of those UFunctions and walk the Blueprint call stack to find which local player
//    the calling code belongs to, then return that player's object instead.
// 2. Input: XInput slot N is what the engine feeds to local player N. We patch the game's XInput imports
//    so each slot can be backed by any physical pad, or by keys on the keyboard.
//
// Loaded from Lua with package.loadlib; exports ignore the lua_State and communicate through small files.
#include <windows.h>
#include <xinput.h>
#include <cstdint>
#include <cstdio>
#include <cstdarg>
#include <share.h>
#include <cstring>
#include <cmath>
#include <fstream>
#include <sstream>
#include <string>
#include <unordered_map>
#include <map>
#include <vector>

using u8 = uint8_t;
static std::string g_dir;
static FILE* g_log;
static void logf(const char* f, ...) {
    if (!g_log) return;
    va_list a; va_start(a, f); vfprintf(g_log, f, a); va_end(a); fputc('\n', g_log); fflush(g_log);
}
template <class T> static T& at(void* p, size_t o) { return *reinterpret_cast<T*>(static_cast<u8*>(p) + o); }

// ---------------------------------------------------------------- engine access
static std::map<std::string, uint64_t> cfg;                    // written by main.lua
static void* A(const char* k) { auto i = cfg.find(k); return i == cfg.end() ? nullptr : (void*)i->second; }
static size_t O(const char* k) { return (size_t)A(k); }
static size_t oOwner, oInstigator, oPawnCtl, oPawnPS, oLocalPlayers, oLPPC, oPCPawn, oPCCam, oInputType;
static void *cPC, *cPawn, *cPS, *cActor, *cComp, *cWidget, *gGI, *fSetOwning;
static const size_t oClass = 0x10, oOuter = 0x20, oIndex = 0x0C;
static size_t oSuper = 0, oFunc = 0, oPrev = 0, oWidgetCtx = 0;
static const int PE_INDEX_DEFAULT = 74;
static int peIndex = PE_INDEX_DEFAULT;
static u8 *exeLo, *exeHi;
static DWORD g_thread;
static int g_force = -1;
static int g_inputType[4] = {-1, -1, -1, -1};

static int numLP() { return gGI ? at<int>(gGI, oLocalPlayers + 8) : 0; }
static void* LP(int k) { return at<void**>(gGI, oLocalPlayers)[k]; }
static void* PCof(int k) { void* l = LP(k); return l ? at<void*>(l, oLPPC) : nullptr; }

enum Kind : u8 { Other, KPC, KPawn, KPS, KActor, KComp, KWidget };
static std::unordered_map<void*, Kind> kinds;
static Kind kindOf(void* o) {
    void* c = at<void*>(o, oClass);
    auto it = kinds.find(c); if (it != kinds.end()) return it->second;
    Kind k = Other;
    for (void* s = c; s; s = at<void*>(s, oSuper)) {
        if (s == cPC) k = KPC; else if (s == cPawn) k = KPawn; else if (s == cPS) k = KPS;
        else if (s == cComp) k = KComp; else if (s == cWidget) k = KWidget; else if (s == cActor) k = KActor; else continue;
        break;
    }
    return kinds[c] = k;
}
static int lpOfPC(void* pc) { if (pc) for (int i = 0, n = numLP(); i < n; i++) if (PCof(i) == pc) return i; return -1; }

static int widgetLP(void* w) {
    int n = numLP();
    if (!oWidgetCtx) {   // PlayerContext is not reflected: find the weak pointer to a LocalPlayer once
        for (size_t o = 0x28; o < 0x420 && !oWidgetCtx; o += 4)
            for (int i = 0; i < n; i++)
                if (at<int>(w, o) == at<int>(LP(i), oIndex) && at<int>(w, o + 4) > 0) { oWidgetCtx = o; logf("UserWidget.PlayerContext at 0x%zx", o); break; }
        if (!oWidgetCtx) return -1;
    }
    for (int i = 0; i < n; i++) if (at<int>(w, oWidgetCtx) == at<int>(LP(i), oIndex)) return i;
    return -1;
}

// Pings, prompts and progress markers: world actors that exist for one player's screen only. They carry no
// owner, so remember which player's code spawned them.
struct Marker { void* cls; size_t comp; }; static Marker g_markers[4]; static void* fSetOwnerLP;
static std::unordered_map<void*, int> markerOwner;
static Marker* markerFor(void* actor) { void* c = at<void*>(actor, oClass); for (auto& m : g_markers) if (m.cls && m.cls == c) return &m; return nullptr; }
static std::unordered_map<void*, int> lastPawnOwner;   // raccoons keep "their" player while briefly unpossessed
static int resolve(void* o, bool weak, int depth = 0) {
    for (; o && depth < 10; depth++) {
        switch (kindOf(o)) {
        case KPC: return lpOfPC(o);
        case KPawn: {
            if (void* c = at<void*>(o, oPawnCtl)) { int r = lpOfPC(c); if (r >= 0) lastPawnOwner[o] = r; return r; }
            if (void* ps = at<void*>(o, oPawnPS)) { int r = lpOfPC(at<void*>(ps, oOwner)); if (r >= 0) return r; }
            if (void* ow = at<void*>(o, oOwner)) { int r = lpOfPC(ow); if (r >= 0) return r; }
            auto i = lastPawnOwner.find(o); return i != lastPawnOwner.end() && i->second < numLP() ? i->second : -1;
        }
        case KPS: return lpOfPC(at<void*>(o, oOwner));
        case KWidget: return widgetLP(o);
        case KActor: {
            if (markerFor(o)) { auto i = markerOwner.find(o); if (i != markerOwner.end() && i->second < numLP()) return i->second; }
            if (!weak) { void* ow = at<void*>(o, oOwner); return ow && kindOf(ow) == KPC ? lpOfPC(ow) : -1; }
            void* ow = at<void*>(o, oOwner); o = ow ? ow : at<void*>(o, oInstigator); continue;
        }
        default: o = at<void*>(o, oOuter); continue;   // components, anim instances, widget parts
        }
    }
    return -1;
}

static void findPrev(void* fr) {   // FFrame::PreviousFrame, recognised by its vtable
    for (size_t o = 0x48; o <= 0xD0; o += 8) {
        void* p = at<void*>(fr, o);
        if (!p || ((uintptr_t)p & 7) || p == fr) continue;
        __try { if (at<void*>(p, 0) == at<void*>(fr, 0)) { oPrev = o; break; } } __except (1) {}
    }
    if (oPrev) logf("FFrame.PreviousFrame at 0x%zx", oPrev);
}
static int contextPlayer(void* stack) {
    if (g_force >= 0) return g_force;
    if (!oPrev) findPrev(stack);
    for (int pass = 0; pass < 2; pass++) {
        void* f = stack;
        for (int i = 0; f && i < 64; i++) {
            if (void* o = at<void*>(f, 0x18)) { int r = resolve(o, pass == 1); if (r >= 0) return r; }
            f = oPrev ? at<void*>(f, oPrev) : nullptr;
        }
    }
    return -1;
}

typedef void (*Exec)(void* ctx, void* stack, void* result);
static Exec oGetPC, oGetPawn, oGetChar, oGetCam, oGetGI, oWGetGI, oCreate, oBegin, oFinish;
static bool active() { return GetCurrentThreadId() == g_thread && numLP() > 1; }

static void hGetPC(void* c, void* s, void* r) {
    oGetPC(c, s, r); if (!active() || *(void**)r != PCof(0)) return;
    int k = contextPlayer(s); if (k > 0) if (void* pc = PCof(k)) *(void**)r = pc;
}
static void pawnish(Exec o, void* c, void* s, void* r) {
    o(c, s, r); if (!active()) return; void* p0 = PCof(0);
    if (!p0 || *(void**)r != at<void*>(p0, oPCPawn)) return;
    int k = contextPlayer(s); if (k > 0) if (void* pc = PCof(k)) *(void**)r = at<void*>(pc, oPCPawn);
}
static void hGetPawn(void* c, void* s, void* r) { pawnish(oGetPawn, c, s, r); }
static void hGetChar(void* c, void* s, void* r) { pawnish(oGetChar, c, s, r); }
static void hGetCam(void* c, void* s, void* r) {
    oGetCam(c, s, r); if (!active()) return; void* p0 = PCof(0);
    if (!p0 || *(void**)r != at<void*>(p0, oPCCam)) return;
    int k = contextPlayer(s); if (k > 0) if (void* pc = PCof(k)) *(void**)r = at<void*>(pc, oPCCam);
}
// Blueprints always fetch the GameInstance right before asking it which button icons to show,
// so this is the moment to make its "current input type" match the player who is asking.
static void typeFor(Exec o, void* c, void* s, void* r) {
    o(c, s, r); if (!active() || !oInputType || *(void**)r != gGI) return;
    int k = contextPlayer(s); if (k < 0) k = 0;
    if (k < 4 && g_inputType[k] >= 0) at<u8>(gGI, oInputType) = (u8)g_inputType[k];
}
static void hGetGI(void* c, void* s, void* r) { typeFor(oGetGI, c, s, r); }
static void hWGetGI(void* c, void* s, void* r) { typeFor(oWGetGI, c, s, r); }
static void hBegin(void* c, void* s, void* r) {
    oBegin(c, s, r); void* a = *(void**)r; if (!a || !active() || !markerFor(a)) return;
    int k = contextPlayer(s); if (k >= 0) markerOwner[a] = k; else markerOwner.erase(a);
}
static void hFinish(void* c, void* s, void* r) {
    oFinish(c, s, r); void* a = *(void**)r; if (!a || !active()) return;
    Marker* m = markerFor(a); auto i = markerOwner.find(a); if (!m || i == markerOwner.end() || i->second >= numLP()) return;
    void* comp = at<void*>(a, m->comp); void* parm = LP(i->second);
    if (comp && parm) (*(void (***)(void*, void*, void*))comp)[peIndex](comp, fSetOwnerLP, &parm);
}
static void hCreate(void* c, void* s, void* r) {
    oCreate(c, s, r); void* w = *(void**)r; if (!w || !active()) return;
    int k = contextPlayer(s); if (k < 0 || widgetLP(w) == k) return;
    if (void* pc = PCof(k)) { void* parm = pc; (*(void (***)(void*, void*, void*))w)[peIndex](w, fSetOwning, &parm); }
}
static void swap(const char* key, Exec& orig, Exec hook) {
    void* f = A(key); if (!f) { logf("missing %s", key); return; }
    if (at<Exec>(f, oFunc) == hook) return;
    orig = at<Exec>(f, oFunc); at<Exec>(f, oFunc) = hook; logf("hooked %s", key);
}

// ---------------------------------------------------------------- input
typedef DWORD(WINAPI* GetState_t)(DWORD, XINPUT_STATE*);
typedef DWORD(WINAPI* SetState_t)(DWORD, XINPUT_VIBRATION*);
typedef DWORD(WINAPI* GetCaps_t)(DWORD, DWORD, XINPUT_CAPABILITIES*);
static GetState_t rGetState; static SetState_t rSetState; static GetCaps_t rGetCaps;
enum Src { None, Pad, Keys, Sim };
struct Bind { int vk, target; float value; };              // target: 0-15 button bit, 16.. axes
enum { LX = 16, LY, RX, RY, LT, RT };
struct Slot { Src src = None; int pad = 0; std::vector<Bind> keys; XINPUT_GAMEPAD sim{}; DWORD packet = 0; XINPUT_GAMEPAD last{}; } g_slot[4];
static CRITICAL_SECTION g_cs; static bool g_input = false, g_owned[256], g_sent[256];
static HWND g_wnd; static WNDPROC g_wndProc;

static int physical(int nth) {   // nth connected controller (0-based) -> XInput user index
    static int map[4] = {-1, -1, -1, -1}; static ULONGLONG t = 0; ULONGLONG now = GetTickCount64();
    if (now - t > 2000 || !t) { t = now; int n = 0; for (int i = 0; i < 4; i++) { XINPUT_STATE s; if (rGetState(i, &s) == ERROR_SUCCESS && n < 4) map[n++] = i; } for (; n < 4; n++) map[n] = -1; }
    return nth >= 0 && nth < 4 ? map[nth] : -1;
}
static bool splitting() { return g_input && numLP() > 1; }
static bool g_testKeys = false;
extern "C" __declspec(dllexport) int core_testkeys(void*) { g_testKeys = true; return 0; }   // test aid: obey keys sent straight to the window
static bool focused() { if (g_testKeys) return false; DWORD pid = 0; GetWindowThreadProcessId(GetForegroundWindow(), &pid); return pid == GetCurrentProcessId(); }

static DWORD WINAPI hGetState(DWORD i, XINPUT_STATE* st) {
    if (i > 3 || !splitting()) return rGetState(i, st);
    EnterCriticalSection(&g_cs); Slot& s = g_slot[i]; DWORD ret = ERROR_DEVICE_NOT_CONNECTED;
    memset(st, 0, sizeof *st);
    if (s.src == Pad) { int p = physical(s.pad); if (p >= 0) ret = rGetState(p, st); }
    // Unreal pairs the first pad that connects with the keyboard user, so a keyboard player 1 needs an idle
    // placeholder in slot 0 or player 2's controller would end up steering player 1.
    else if (s.src == None && i == 0) { st->dwPacketNumber = 1; ret = ERROR_SUCCESS; }
    else if (s.src == Sim || s.src == Keys) {
        XINPUT_GAMEPAD g = s.sim;
        if (s.src == Keys) {
            memset(&g, 0, sizeof g); float ax[6] = {};
            bool fg = focused();   // in the background only keys sent straight to the window count
            for (auto& b : s.keys) if (fg ? (GetAsyncKeyState(b.vk) & 0x8000) != 0 : g_sent[b.vk]) { if (b.target < 16) g.wButtons |= 1 << b.target; else ax[b.target - 16] += b.value; }
            auto stick = [](float x, float y, SHORT& ox, SHORT& oy) { float l = sqrtf(x * x + y * y); if (l > 1) { x /= l; y /= l; } ox = (SHORT)(x * 32767); oy = (SHORT)(y * 32767); };
            stick(ax[0], ax[1], g.sThumbLX, g.sThumbLY); stick(ax[2], ax[3], g.sThumbRX, g.sThumbRY);
            g.bLeftTrigger = ax[4] > 0 ? 255 : 0; g.bRightTrigger = ax[5] > 0 ? 255 : 0;
        }
        if (memcmp(&g, &s.last, sizeof g)) { s.last = g; s.packet++; }
        st->Gamepad = g; st->dwPacketNumber = s.packet; ret = ERROR_SUCCESS;
    }
    LeaveCriticalSection(&g_cs); return ret;
}
static DWORD WINAPI hSetState(DWORD i, XINPUT_VIBRATION* v) {
    if (i > 3 || !splitting()) return rSetState(i, v);
    if (g_slot[i].src == Pad) { int p = physical(g_slot[i].pad); if (p >= 0) return rSetState(p, v); return ERROR_DEVICE_NOT_CONNECTED; }
    return g_slot[i].src == None ? ERROR_DEVICE_NOT_CONNECTED : ERROR_SUCCESS;
}
static DWORD WINAPI hGetCaps(DWORD i, DWORD f, XINPUT_CAPABILITIES* c) {
    if (i > 3 || !splitting()) return rGetCaps(i, f, c);
    if (g_slot[i].src == Pad) { int p = physical(g_slot[i].pad); return p >= 0 ? rGetCaps(p, f, c) : ERROR_DEVICE_NOT_CONNECTED; }
    if (g_slot[i].src == None) return ERROR_DEVICE_NOT_CONNECTED;
    memset(c, 0, sizeof *c); c->Type = XINPUT_DEVTYPE_GAMEPAD; c->SubType = XINPUT_DEVSUBTYPE_GAMEPAD; c->Gamepad.wButtons = 0xF3FF; return ERROR_SUCCESS;
}
// Keys that belong to a keyboard-as-gamepad player must not reach player 1.
static LRESULT CALLBACK wndProc(HWND h, UINT m, WPARAM w, LPARAM l) {
    if ((m == WM_KEYDOWN || m == WM_KEYUP || m == WM_SYSKEYDOWN || m == WM_SYSKEYUP) && splitting()) {
        UINT vk = (UINT)w; bool ext = (l >> 24) & 1;
        if (vk == VK_SHIFT) vk = MapVirtualKeyW((l >> 16) & 0xFF, MAPVK_VSC_TO_VK_EX);
        else if (vk == VK_CONTROL) vk = ext ? VK_RCONTROL : VK_LCONTROL; else if (vk == VK_MENU) vk = ext ? VK_RMENU : VK_LMENU;
        if (vk < 256 && g_owned[vk]) { g_sent[vk] = m == WM_KEYDOWN || m == WM_SYSKEYDOWN; return 0; }
    }
    if (m == WM_KILLFOCUS || m == WM_SETFOCUS) memset(g_sent, 0, sizeof g_sent);
    return CallWindowProcW(g_wndProc, h, m, w, l);
}
static BOOL CALLBACK findWnd(HWND h, LPARAM) {
    DWORD pid; GetWindowThreadProcessId(h, &pid); wchar_t c[64] = L""; GetClassNameW(h, c, 64);
    if (pid == GetCurrentProcessId() && !wcscmp(c, L"UnrealWindow") && IsWindowVisible(h)) { g_wnd = h; return FALSE; } return TRUE;
}
static void patchXInput() {
    u8* b = (u8*)GetModuleHandleW(nullptr); auto nt = (IMAGE_NT_HEADERS*)(b + ((IMAGE_DOS_HEADER*)b)->e_lfanew);
    HMODULE x = LoadLibraryW(L"XINPUT1_4.dll"); if (!x) { logf("xinput not loaded"); return; }
    struct { const char* n; void* h; void** o; } t[] = {{"XInputGetState", hGetState, (void**)&rGetState}, {"XInputSetState", hSetState, (void**)&rSetState}, {"XInputGetCapabilities", hGetCaps, (void**)&rGetCaps}};
    for (auto& e : t) *e.o = GetProcAddress(x, e.n);
    // The game delay-loads XInput, so match by name and overwrite the slot whether or not it is resolved yet.
    auto patch = [&](DWORD iat, DWORD names) {
        auto th = (IMAGE_THUNK_DATA*)(b + iat); auto nm = (IMAGE_THUNK_DATA*)(b + names);
        for (; nm->u1.AddressOfData; th++, nm++) for (auto& e : t) {
            if (IMAGE_SNAP_BY_ORDINAL(nm->u1.Ordinal) || strcmp((char*)((IMAGE_IMPORT_BY_NAME*)(b + nm->u1.AddressOfData))->Name, e.n)) continue;
            DWORD old; VirtualProtect(&th->u1.Function, 8, PAGE_READWRITE, &old); th->u1.Function = (ULONGLONG)e.h; VirtualProtect(&th->u1.Function, 8, old, &old); logf("patched %s", e.n);
        } };
    auto& d = nt->OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_IMPORT];
    if (d.VirtualAddress) for (auto i = (IMAGE_IMPORT_DESCRIPTOR*)(b + d.VirtualAddress); i->Name; i++) if (!_strnicmp((char*)b + i->Name, "xinput", 6)) patch(i->FirstThunk, i->OriginalFirstThunk);
    auto& y = nt->OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_DELAY_IMPORT];
    if (y.VirtualAddress) for (auto i = (IMAGE_DELAYLOAD_DESCRIPTOR*)(b + y.VirtualAddress); i->DllNameRVA; i++) if (!_strnicmp((char*)b + i->DllNameRVA, "xinput", 6)) patch(i->ImportAddressTableRVA, i->ImportNameTableRVA);
}

// ---------------------------------------------------------------- exports
extern "C" __declspec(dllexport) int core_init(void*) {
    std::ifstream f(g_dir + "core.txt"); std::string k, v; cfg.clear(); while (f >> k >> v) cfg[k] = strtoull(v.c_str(), nullptr, 16);
    g_thread = GetCurrentThreadId(); kinds.clear(); lastPawnOwner.clear();
    oOwner = O("oOwner"); oInstigator = O("oInstigator"); oPawnCtl = O("oPawnCtl"); oPawnPS = O("oPawnPS"); oLocalPlayers = O("oLocalPlayers");
    oLPPC = O("oLPPC"); oPCPawn = O("oPCPawn"); oPCCam = O("oPCCam"); oInputType = O("oInputType");
    cPC = A("cPC"); cPawn = A("cPawn"); cPS = A("cPS"); cActor = A("cActor"); cComp = A("cComp"); cWidget = A("cWidget"); fSetOwning = A("fSetOwning");
    u8* b = (u8*)GetModuleHandleW(nullptr); auto nt = (IMAGE_NT_HEADERS*)(b + ((IMAGE_DOS_HEADER*)b)->e_lfanew); exeLo = b; exeHi = b + nt->OptionalHeader.SizeOfImage;
    if (!oSuper) for (size_t o = 0x28; o < 0x80; o += 8) if (at<void*>(cPC, o) == A("cController")) { oSuper = o; break; }
    if (!oFunc) for (size_t o = 0xB0; o < 0x120; o += 8) { u8* p = at<u8*>(A("fGetPC"), o); if (p > exeLo && p < exeHi) { oFunc = o; break; } }
    logf("Super 0x%zx Func 0x%zx", oSuper, oFunc);
    if (!oSuper || !oFunc || !A("gGI")) { logf("init FAILED"); return 0; }
    if (void* pe = A("dbgPE")) for (int i = 60; i < 100; i++) if (at<void**>(A("gGI"), 0)[i] == pe) logf("ProcessEvent index %d", i);
    gGI = A("gGI");
    swap("fGetPC", oGetPC, hGetPC); swap("fGetPawn", oGetPawn, hGetPawn); swap("fGetChar", oGetChar, hGetChar);
    swap("fGetCam", oGetCam, hGetCam); swap("fGetGI", oGetGI, hGetGI); swap("fCreate", oCreate, hCreate); swap("fWGetGI", oWGetGI, hWGetGI);
    fSetOwnerLP = A("fSetOwnerLP");
    for (int i = 0; i < 4; i++) { char k[16]; sprintf_s(k, "marker%d", i); g_markers[i].cls = A(k); sprintf_s(k, "mcomp%d", i); g_markers[i].comp = O(k); }
    if (fSetOwnerLP) { swap("fBegin", oBegin, hBegin); swap("fFinish", oFinish, hFinish); }
    return 0;
}
static int bindTarget(const std::string& n, float& v) {
    static const std::map<std::string, std::pair<int, float>> m = {{"DUp", {0, 1.f}}, {"DDown", {1, 1}}, {"DLeft", {2, 1}}, {"DRight", {3, 1}}, {"Start", {4, 1}}, {"Back", {5, 1}}, {"L3", {6, 1}}, {"R3", {7, 1}},
        {"LB", {8, 1}}, {"RB", {9, 1}}, {"A", {12, 1}}, {"B", {13, 1}}, {"X", {14, 1}}, {"Y", {15, 1}}, {"MoveLeft", {LX, -1}}, {"MoveRight", {LX, 1}}, {"MoveUp", {LY, 1}}, {"MoveDown", {LY, -1}},
        {"LookLeft", {RX, -1}}, {"LookRight", {RX, 1}}, {"LookUp", {RY, 1}}, {"LookDown", {RY, -1}}, {"LT", {LT, 1}}, {"RT", {RT, 1}}};
    auto i = m.find(n); if (i == m.end()) return -1; v = i->second.second; return i->second.first;
}
// input.txt lines:  slot <0-3> none | pad <n> | keys | sim ... ;  key <slot> <target> <vk hex> <strength> ;  glyph <slot> <0|1|-1>
extern "C" __declspec(dllexport) int core_input(void*) {
    std::ifstream f(g_dir + "input.txt"); std::string line; EnterCriticalSection(&g_cs);
    memset(g_owned, 0, sizeof g_owned); for (auto& s : g_slot) { s.src = None; s.keys.clear(); }
    while (std::getline(f, line)) {
        std::istringstream l(line); std::string c, t; int i; if (!(l >> c >> i) || i < 0 || i > 3) continue; Slot& s = g_slot[i];
        if (c == "slot") { l >> t; if (t == "pad") { s.src = Pad; l >> s.pad; } else if (t == "keys") s.src = Keys;
            else if (t == "sim") { s.src = Sim; int b = 0, lt = 0, rt = 0, x = 0, y = 0, rx = 0, ry = 0; l >> b >> lt >> rt >> x >> y >> rx >> ry; s.sim = {(WORD)b, (BYTE)lt, (BYTE)rt, (SHORT)x, (SHORT)y, (SHORT)rx, (SHORT)ry}; } }
        else if (c == "key") { int vk; float st = 1, v; l >> t >> std::hex >> vk >> std::dec >> st; int g = bindTarget(t, v); if (g >= 0 && vk > 0 && vk < 256) { s.keys.push_back({vk, g, g >= 16 ? v * st : 1}); g_owned[vk] = true; } }
        else if (c == "glyph") l >> g_inputType[i];
    }
    LeaveCriticalSection(&g_cs);
    if (!rGetState) patchXInput();
    if (!g_wndProc) { EnumWindows(findWnd, 0); if (g_wnd) g_wndProc = (WNDPROC)SetWindowLongPtrW(g_wnd, GWLP_WNDPROC, (LONG_PTR)wndProc); logf("window %p", g_wnd); }
    g_input = rGetState != nullptr; return 0;
}
// Diagnostic: how the engine maps input devices to users, and users to local players.
extern "C" __declspec(dllexport) int core_devices(void*) {
    void* lib = A("oDevLib"); if (!lib) return 0;
    auto call = [&](const char* fn, void* parms) { if (void* f = A(fn)) (*(void (***)(void*, void*, void*))lib)[peIndex](lib, f, parms); };
    for (int d = 0; d < 6; d++) { int p[2] = {d, -9}; call("fDevUser", p); u8 q[16] = {}; *(int*)q = d; call("fDevState", q); logf("device %d -> user %d, connection state %d", d, p[1], q[4]); }
    for (int i = 0; i < numLP(); i++) { u8* l = (u8*)LP(i); logf("player %d: ControllerId %d, ints around it: %d %d %d %d %d", i, at<int>(l, 232), at<int>(l, 220), at<int>(l, 224), at<int>(l, 228), at<int>(l, 236), at<int>(l, 240)); }
    return 0;
}
#define CTX(n, v) extern "C" __declspec(dllexport) int n(void*) { g_force = v; return 0; }
CTX(ctx_none, -1) CTX(ctx_0, 0) CTX(ctx_1, 1) CTX(ctx_2, 2) CTX(ctx_3, 3)

BOOL WINAPI DllMain(HINSTANCE h, DWORD r, void*) {
    if (r == DLL_PROCESS_ATTACH) {
        InitializeCriticalSection(&g_cs); char p[MAX_PATH]; GetModuleFileNameA(h, p, MAX_PATH); g_dir = p; g_dir.resize(g_dir.find_last_of('\\') + 1);
        g_log = _fsopen((g_dir + "splitcore.log").c_str(), "w", _SH_DENYNO); DisableThreadLibraryCalls(h);
    }
    return TRUE;
}
