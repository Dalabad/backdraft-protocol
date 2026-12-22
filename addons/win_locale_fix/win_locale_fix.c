// Works around a crash (0xC0000374, heap corruption) in Godot's official Windows builds.
// While shaders compile on several threads, glslang parses long float literals through
// libstdc++, which calls msvcrt's setlocale() around every number. msvcrt frees its locale
// strings twice when threads race there. This happens on a first start, when the shader
// cache is empty. With every category already "C", msvcrt keeps no strings on the heap and
// the race is gone. Details: https://github.com/godotengine/godot/issues/125036
// Remove this add-on once the project uses a Godot version that fixes the issue.
//
// Build (Zig 0.13 or later):
//   zig cc -target x86_64-windows-gnu -shared -Os -s -o win_locale_fix.dll win_locale_fix.c

#include <windows.h>
#include <locale.h>
#include <stdint.h>

// The part of gdextension_interface.h that is needed here.
typedef struct {
	int minimum_initialization_level;
	void *userdata;
	void (*initialize)(void *userdata, int level);
	void (*deinitialize)(void *userdata, int level);
} GDExtensionInitialization;

static void no_op(void *userdata, int level) {
	(void)userdata;
	(void)level;
}

__declspec(dllexport) uint8_t win_locale_fix_init(void *get_proc_address, void *library, GDExtensionInitialization *init) {
	(void)get_proc_address;
	(void)library;
	// Godot's own msvcrt.dll, not the C runtime this library links to.
	HMODULE crt = GetModuleHandleW(L"msvcrt.dll");
	if (crt) {
		typedef char *(__cdecl *SetLocale)(int, const char *);
		SetLocale set_locale = (SetLocale)(void *)GetProcAddress(crt, "setlocale");
		if (set_locale) {
			set_locale(LC_ALL, "C");
		}
	}
	init->minimum_initialization_level = 0; // GDEXTENSION_INITIALIZATION_CORE
	init->userdata = NULL;
	init->initialize = no_op;
	init->deinitialize = no_op;
	return 1;
}
