#define _GNU_SOURCE
#include <dlfcn.h>
/* Godot opens extensions with RTLD_DEEPBIND, which sanitizers refuse:
   take the flag off so the thread sanitizer can watch the library. */
void *dlopen(const char *file, int mode) {
	static void *(*next)(const char *, int) = 0;
	if (!next) next = (void *(*)(const char *, int))dlsym(RTLD_NEXT, "dlopen");
	return next(file, mode & ~RTLD_DEEPBIND);
}
