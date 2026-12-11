#import "SDLTouchInput.h"
#include "AmethystSDL/SDL3/SDL.h"
#include <dlfcn.h>
#include <stdatomic.h>

static atomic_bool sdlTouchEnabled;

static struct {
    __typeof__(&SDL_GetKeyboardFocus) GetKeyboardFocus;
    __typeof__(&SDL_GetWindowID) GetWindowID;
    __typeof__(&SDL_GetWindowProperties) GetWindowProperties;
    __typeof__(&SDL_GetPointerProperty) GetPointerProperty;
    __typeof__(&SDL_GetWindowRelativeMouseMode) GetWindowRelativeMouseMode;
    __typeof__(&SDL_GetWindowSize) GetWindowSize;
    __typeof__(&SDL_GetKeyFromScancode) GetKeyFromScancode;
    __typeof__(&SDL_SetModState) SetModState;
    __typeof__(&SDL_PushEvent) PushEvent;
} amethystSDL;

static SDL_Window *SDLTouchFocusedWindow(void) {
    if (!atomic_load(&sdlTouchEnabled)) return NULL;
    return amethystSDL.GetKeyboardFocus();
}

void AmethystSDLTouchEnable(void *handle) {
    if (atomic_load(&sdlTouchEnabled)) return;
#define LOAD(name) amethystSDL.name = (__typeof__(amethystSDL.name))dlsym(handle, "SDL_" #name)
    LOAD(GetKeyboardFocus);
    LOAD(GetWindowID);
    LOAD(GetWindowProperties);
    LOAD(GetPointerProperty);
    LOAD(GetWindowRelativeMouseMode);
    LOAD(GetWindowSize);
    LOAD(GetKeyFromScancode);
    LOAD(SetModState);
    LOAD(PushEvent);
#undef LOAD
    if (!amethystSDL.GetKeyboardFocus || !amethystSDL.GetWindowID ||
        !amethystSDL.GetWindowProperties || !amethystSDL.GetPointerProperty ||
        !amethystSDL.GetWindowRelativeMouseMode || !amethystSDL.GetWindowSize ||
        !amethystSDL.GetKeyFromScancode || !amethystSDL.SetModState || !amethystSDL.PushEvent) {
        NSLog(@"[SDL Touch] Could not resolve input APIs");
        return;
    }
    atomic_store(&sdlTouchEnabled, true);
}

UIWindow *AmethystSDLTouchWindow(void) {
    SDL_Window *window = SDLTouchFocusedWindow();
    if (!window) return nil;
    return (__bridge UIWindow *)amethystSDL.GetPointerProperty(
        amethystSDL.GetWindowProperties(window), SDL_PROP_WINDOW_UIKIT_WINDOW_POINTER, NULL);
}

BOOL AmethystSDLTouchRelativeMode(void) {
    SDL_Window *window = SDLTouchFocusedWindow();
    return window && amethystSDL.GetWindowRelativeMouseMode(window);
}

static SDL_Scancode SDLTouchScancode(int key) {
    if (key >= GLFW_KEY_A && key <= GLFW_KEY_Z) return SDL_SCANCODE_A + key - GLFW_KEY_A;
    if (key >= GLFW_KEY_1 && key <= GLFW_KEY_9) return SDL_SCANCODE_1 + key - GLFW_KEY_1;
    if (key >= GLFW_KEY_F1 && key <= GLFW_KEY_F12) return SDL_SCANCODE_F1 + key - GLFW_KEY_F1;
    switch (key) {
        case GLFW_KEY_0: return SDL_SCANCODE_0;
        case GLFW_KEY_SPACE: return SDL_SCANCODE_SPACE;
        case GLFW_KEY_ESCAPE: return SDL_SCANCODE_ESCAPE;
        case GLFW_KEY_ENTER: return SDL_SCANCODE_RETURN;
        case GLFW_KEY_TAB: return SDL_SCANCODE_TAB;
        case GLFW_KEY_BACKSPACE: return SDL_SCANCODE_BACKSPACE;
        case GLFW_KEY_DPAD_UP: return SDL_SCANCODE_UP;
        case GLFW_KEY_DPAD_DOWN: return SDL_SCANCODE_DOWN;
        case GLFW_KEY_DPAD_LEFT: return SDL_SCANCODE_LEFT;
        case GLFW_KEY_DPAD_RIGHT: return SDL_SCANCODE_RIGHT;
        case GLFW_KEY_LEFT_SHIFT: return SDL_SCANCODE_LSHIFT;
        case GLFW_KEY_RIGHT_SHIFT: return SDL_SCANCODE_RSHIFT;
        case GLFW_KEY_LEFT_CONTROL: return SDL_SCANCODE_LCTRL;
        case GLFW_KEY_RIGHT_CONTROL: return SDL_SCANCODE_RCTRL;
        case GLFW_KEY_LEFT_ALT: return SDL_SCANCODE_LALT;
        case GLFW_KEY_RIGHT_ALT: return SDL_SCANCODE_RALT;
        case GLFW_KEY_LEFT_SUPER: return SDL_SCANCODE_LGUI;
        case GLFW_KEY_RIGHT_SUPER: return SDL_SCANCODE_RGUI;
        default: return SDL_SCANCODE_UNKNOWN;
    }
}

static BOOL SDLTouchSendKey(int key, int action, int mods) {
    SDL_Window *window = SDLTouchFocusedWindow();
    if (!window) return NO;
    SDL_Scancode scancode = SDLTouchScancode(key);
    if (scancode == SDL_SCANCODE_UNKNOWN) return YES;
    static SDL_Keymod heldModifiers;
    static const SDL_Keymod modifierBits[] = {
        SDL_KMOD_LCTRL, SDL_KMOD_LSHIFT, SDL_KMOD_LALT, SDL_KMOD_LGUI,
        SDL_KMOD_RCTRL, SDL_KMOD_RSHIFT, SDL_KMOD_RALT, SDL_KMOD_RGUI,
    };
    if (scancode >= SDL_SCANCODE_LCTRL && scancode <= SDL_SCANCODE_RGUI) {
        SDL_Keymod bit = modifierBits[scancode - SDL_SCANCODE_LCTRL];
        if (action) heldModifiers |= bit;
        else heldModifiers &= ~bit;
    }
    SDL_Keymod sdlMods = heldModifiers;
    if ((mods & GLFW_MOD_SHIFT) && !(sdlMods & SDL_KMOD_SHIFT)) sdlMods |= SDL_KMOD_LSHIFT;
    if ((mods & GLFW_MOD_CONTROL) && !(sdlMods & SDL_KMOD_CTRL)) sdlMods |= SDL_KMOD_LCTRL;
    if ((mods & GLFW_MOD_ALT) && !(sdlMods & SDL_KMOD_ALT)) sdlMods |= SDL_KMOD_LALT;
    if ((mods & GLFW_MOD_SUPER) && !(sdlMods & SDL_KMOD_GUI)) sdlMods |= SDL_KMOD_LGUI;
    amethystSDL.SetModState(sdlMods);
    SDL_Event event = {0};
    event.key.type = action ? SDL_EVENT_KEY_DOWN : SDL_EVENT_KEY_UP;
    event.key.windowID = amethystSDL.GetWindowID(window);
    event.key.scancode = scancode;
    event.key.key = amethystSDL.GetKeyFromScancode(scancode, sdlMods, true);
    event.key.mod = sdlMods;
    event.key.down = action != 0;
    event.key.repeat = action == 2;
    amethystSDL.PushEvent(&event);
    return YES;
}

static CGPoint sdlCursor;

static BOOL SDLTouchSendCursor(char action, CGFloat x, CGFloat y) {
    SDL_Window *window = SDLTouchFocusedWindow();
    if (!window) return NO;
    SDL_Event event = {0};
    if (amethystSDL.GetWindowRelativeMouseMode(window)) {
        if (action != ACTION_MOVE_MOTION) return YES;
        event.motion.xrel = x;
        event.motion.yrel = y;
    } else {
        int width, height;
        if (windowWidth <= 0 || windowHeight <= 0 ||
            !amethystSDL.GetWindowSize(window, &width, &height)) return YES;
        CGPoint position = CGPointMake(x * width / windowWidth, y * height / windowHeight);
        event.motion.xrel = position.x - sdlCursor.x;
        event.motion.yrel = position.y - sdlCursor.y;
        sdlCursor = position;
    }
    event.motion.type = SDL_EVENT_MOUSE_MOTION;
    event.motion.windowID = amethystSDL.GetWindowID(window);
    event.motion.x = sdlCursor.x;
    event.motion.y = sdlCursor.y;
    amethystSDL.PushEvent(&event);
    return YES;
}

static BOOL SDLTouchSendButton(int button, int action) {
    SDL_Window *window = SDLTouchFocusedWindow();
    if (!window) return NO;
    if (button < GLFW_MOUSE_BUTTON_LEFT || button > GLFW_MOUSE_BUTTON_MIDDLE) return YES;
    static const Uint8 buttons[] = {SDL_BUTTON_LEFT, SDL_BUTTON_RIGHT, SDL_BUTTON_MIDDLE};
    SDL_Event event = {0};
    event.button.type = action ? SDL_EVENT_MOUSE_BUTTON_DOWN : SDL_EVENT_MOUSE_BUTTON_UP;
    event.button.windowID = amethystSDL.GetWindowID(window);
    event.button.button = buttons[button];
    event.button.down = action != 0;
    event.button.clicks = 1;
    event.button.x = sdlCursor.x;
    event.button.y = sdlCursor.y;
    amethystSDL.PushEvent(&event);
    return YES;
}

static BOOL SDLTouchSendScroll(CGFloat x, CGFloat y) {
    SDL_Window *window = SDLTouchFocusedWindow();
    if (!window) return NO;
    SDL_Event event = {0};
    event.wheel.type = SDL_EVENT_MOUSE_WHEEL;
    event.wheel.windowID = amethystSDL.GetWindowID(window);
    event.wheel.x = x;
    event.wheel.y = y;
    event.wheel.mouse_x = sdlCursor.x;
    event.wheel.mouse_y = sdlCursor.y;
    amethystSDL.PushEvent(&event);
    return YES;
}
