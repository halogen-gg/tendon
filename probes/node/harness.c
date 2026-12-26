#define _CRT_SECURE_NO_WARNINGS
/* Loads the extension without Godot and does what Godot never would: leaves out functions, reports
 * another version, reuses freed handles. Counts every allocation. Usage: harness LIBRARY */
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "gdextension_interface.h"

#ifdef _WIN32
#include <windows.h>
#define OPEN(p) ((void *)LoadLibraryA(p))
#define FIND(l, s) ((void *)GetProcAddress((HMODULE)(l), s))
#define CLOSE(l) (FreeLibrary((HMODULE)(l)) != 0)
#define THREAD(name) static DWORD WINAPI name(void *p)
#define RUN(f, p) do { HANDLE t = CreateThread(NULL, 0, f, p, 0, NULL); WaitForSingleObject(t, INFINITE); CloseHandle(t); } while (0)
#else
#include <dlfcn.h>
#include <pthread.h>
#define OPEN(p) dlopen(p, RTLD_NOW | RTLD_LOCAL)
#define FIND(l, s) dlsym(l, s)
#define CLOSE(l) (dlclose(l) == 0)
#define THREAD(name) static void *name(void *p)
#define RUN(f, p) do { pthread_t t; if (!pthread_create(&t, NULL, f, p)) pthread_join(t, NULL); } while (0)
#endif

typedef struct { int64_t type, value, unused; } Variant;
_Static_assert(sizeof(Variant) == 24, "same size as Godot's");

static int checks, failures, blocks, allocations, names, errors, objects;
static const char *missing = "";
#define NUMBER_OF(x) #x
#define NUMBER(x) NUMBER_OF(x)
// The version the library was built for, and another one.
#ifndef ENGINE_MINOR
#define ENGINE_MINOR 8
#endif
#define OTHER_MINOR 6
static uint32_t minor = ENGINE_MINOR;
static GDExtensionClassCreationInfo6 class_info;
static struct { char name[32]; GDExtensionClassMethodInfo info; } methods[16];
static int method_count, registered;
static char last_error[256];
static GDExtensionClassInstancePtr last_instance;

static void check(bool ok, const char *what) {
    checks++;
    failures += !ok;
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
}

/* A typed call, as compiled GDScript makes it. Refused calls have to give 0. */
static int64_t typed(const char *name, GDExtensionClassInstancePtr on, int64_t arg) {
    GDExtensionConstTypePtr args[] = {&arg};
    int64_t ret = -1;
    for (int i = 0; i < method_count; i++)
        if (!strcmp(methods[i].name, name)) methods[i].info.ptrcall_func(methods[i].info.method_userdata, on, args, &ret);
    return ret;
}

/* While set, the engine's allocator calls the extension back through this instance. */
static GDExtensionClassInstancePtr nested;
static int nested_ok;

static void *mem_alloc2(size_t n, GDExtensionBool pad) {
    (void)pad;
    if (nested) {
        GDExtensionClassInstancePtr on = nested;
        nested = NULL;
        nested_ok = typed("answer", on, 0) == 42 && typed("trap", on, 0) == 0 && typed("answer", NULL, 0) == 0 && typed("add", on, 6) == 7;
    }
    blocks++, allocations++;
    return memset(malloc(n), 0xAA, n);
}
static void *mem_realloc2(void *p, size_t n, GDExtensionBool pad) { (void)pad; allocations++; return realloc(p, n); }
static void mem_free2(void *p, GDExtensionBool pad) { (void)pad; blocks--; free(p); }
static void get_version(GDExtensionGodotVersion2 *v) { memset(v, 0, sizeof *v); v->major = 4; v->minor = minor; }
static void print_error(const char *d, const char *f, const char *file, int32_t line, GDExtensionBool n) {
    (void)f, (void)file, (void)line, (void)n;
    errors += d != NULL;
    snprintf(last_error, sizeof last_error, "%s", d);
}

/* A StringName here is an index into `interned`, so equal names are equal words, as in Godot. */
enum { NAMES = 4096, LONGEST = 64 };
static char interned[NAMES][LONGEST];
static void new_name(GDExtensionUninitializedStringNamePtr out, const char *text, GDExtensionBool is_static) {
    (void)is_static;
    size_t i = 1;
    while (i < NAMES && interned[i][0] && strcmp(interned[i] + 1, text)) i++;
    if (i == NAMES || strlen(text) > LONGEST - 2) {
        printf("FAIL no room for the name %s\n", text);
        exit(1);
    }
    interned[i][0] = 1;
    strcpy(interned[i] + 1, text);
    *(uint64_t *)out = i;
    names++;
}
static const char *text_of(GDExtensionConstStringNamePtr p) { return interned[*(const uint64_t *)p] + 1; }
static void free_name(GDExtensionTypePtr p) { (void)p; names--; }
static void new_string(GDExtensionUninitializedStringPtr out, const char *text) { (void)text; *(uint64_t *)out = 1; names++; }

static void from_value(GDExtensionUninitializedVariantPtr out, GDExtensionTypePtr in) {
    *(Variant *)out = (Variant){GDEXTENSION_VARIANT_TYPE_INT, *(int64_t *)in, 0};
}
static void to_value(GDExtensionUninitializedTypePtr out, GDExtensionVariantPtr in) { *(int64_t *)out = ((Variant *)in)->value; }
static GDExtensionVariantFromTypeConstructorFunc from_type(GDExtensionVariantType t) { (void)t; return from_value; }
static GDExtensionTypeFromVariantConstructorFunc to_type(GDExtensionVariantType t) { (void)t; return to_value; }
static GDExtensionVariantType type_of(GDExtensionConstVariantPtr v) { return (GDExtensionVariantType)((const Variant *)v)->type; }
static GDExtensionPtrDestructor destructor(GDExtensionVariantType t) { (void)t; return free_name; }
static void variant_destroy(GDExtensionVariantPtr v) { (void)v; }
static GDExtensionPtrUtilityFunction utility(GDExtensionConstStringNamePtr n, GDExtensionInt h) { (void)n, (void)h; return NULL; }
static GDExtensionMethodBindPtr method_bind(GDExtensionConstStringNamePtr c, GDExtensionConstStringNamePtr m, GDExtensionInt h) {
    (void)c, (void)m, (void)h;
    return NULL;
}

static GDExtensionObjectPtr construct(GDExtensionConstStringNamePtr n) { (void)n; objects++; return (void *)(size_t)(0x1000 + objects); }
static void set_instance(GDExtensionObjectPtr o, GDExtensionConstStringNamePtr n, GDExtensionClassInstancePtr i) {
    (void)o, (void)n;
    last_instance = i;
}
static void register_class(GDExtensionClassLibraryPtr l, GDExtensionConstStringNamePtr n, GDExtensionConstStringNamePtr p,
                           const GDExtensionClassCreationInfo6 *info) {
    (void)l;
    registered += !strcmp(text_of(n), "TendonProbe") && !strcmp(text_of(p), "Node");
    class_info = *info;
}
static void register_method(GDExtensionClassLibraryPtr l, GDExtensionConstStringNamePtr c, const GDExtensionClassMethodInfo *m) {
    (void)l, (void)c;
    strcpy(methods[method_count % 16].name, text_of(m->name));
    methods[method_count++ % 16].info = *m;
}
static void unregister(GDExtensionClassLibraryPtr l, GDExtensionConstStringNamePtr n) { (void)l, (void)n; registered--; }

/* Stands in for everything the extension has to find but must not call here. */
static void unexpected(void) {
    puts("FAIL called an engine function this harness does not provide");
    fflush(stdout);
    exit(3);
}

static GDExtensionInterfaceFunctionPtr get_proc(const char *name) {
    static const struct { const char *name; GDExtensionInterfaceFunctionPtr f; } table[] = {
#define F(n, f) {n, (GDExtensionInterfaceFunctionPtr)f}
        F("mem_alloc2", mem_alloc2), F("mem_realloc2", mem_realloc2), F("mem_free2", mem_free2),
        F("get_godot_version2", get_version), F("print_error", print_error),
        F("string_name_new_with_latin1_chars", new_name), F("string_new_with_utf8_chars", new_string),
        F("get_variant_from_type_constructor", from_type), F("get_variant_to_type_constructor", to_type),
        F("variant_get_type", type_of), F("variant_get_ptr_destructor", destructor), F("variant_destroy", variant_destroy),
        F("variant_get_ptr_utility_function", utility), F("classdb_get_method_bind", method_bind),
        F("classdb_construct_object3", construct), F("object_set_instance", set_instance),
        F("classdb_register_extension_class6", register_class),
        F("classdb_register_extension_class_method", register_method),
        F("classdb_unregister_extension_class", unregister),
    };
    if (!strcmp(name, missing)) return NULL;
    for (size_t i = 0; i < sizeof table / sizeof *table; i++)
        if (!strcmp(name, table[i].name)) return table[i].f;
    return unexpected;
}

static GDExtensionCallError call(const char *name, GDExtensionClassInstancePtr on, Variant *arg, Variant *ret) {
    GDExtensionCallError error = {GDEXTENSION_CALL_OK, 0, 0};
    GDExtensionConstVariantPtr args[] = {arg};
    *ret = (Variant){0, 0, 0};
    for (int i = 0; i < method_count; i++)
        if (!strcmp(methods[i].name, name))
            methods[i].info.call_func(methods[i].info.method_userdata, on, args, arg != NULL, ret, &error);
    return error;
}

THREAD(from_thread) { *(int64_t *)p = typed("answer", *(void **)p, 0); return 0; }

int main(int argc, char **argv) {
    void *library = argc == 2 ? OPEN(argv[1]) : NULL;
    check(library != NULL, "library loads");
    if (!library) return 1;
    GDExtensionInitializationFunction entry = (GDExtensionInitializationFunction)FIND(library, "tendon_entry");
    uint64_t (*last_trap)(void) = (uint64_t (*)(void))FIND(library, "blood_cdylib_last_trap");
    check(entry && last_trap, "entry symbol found");
    if (!entry || !last_trap) return 1;

    int token;
    GDExtensionInitialization init = {0};
    check(!entry(NULL, &token, &init) && !entry(get_proc, &token, NULL), "null arguments refused");
    missing = "mem_alloc2";
    check(!entry(get_proc, &token, &init) && blocks == 0, "engine without an allocator refused");
    missing = "classdb_register_extension_class6";
    check(!entry(get_proc, &token, &init) && blocks == 0, "engine with a missing function refused");
    check(strstr(last_error, "no classdb_register_extension_class6.") && strstr(last_error, "needs Godot 4." NUMBER(ENGINE_MINOR)), "the error names the function");
    missing = "";
    minor = OTHER_MINOR;
    check(!entry(get_proc, &token, &init) && blocks == 0 && names == 0, "engine of another version refused");
    check(strstr(last_error, "this is Godot 4." NUMBER(OTHER_MINOR)) && strstr(last_error, "built for 4." NUMBER(ENGINE_MINOR)), "the error names both versions");
    minor = ENGINE_MINOR;
    check(errors == 3 && init.initialize == NULL, "each refusal is reported, nothing is filled in");

    check(entry(get_proc, &token, &init) == 1, "entry accepts the right engine");
    check(init.minimum_initialization_level == GDEXTENSION_INITIALIZATION_SCENE && init.initialize && init.deinitialize,
          "initialization struct filled in");
    for (int level = 0; level <= 3; level++) init.initialize(init.userdata, (GDExtensionInitializationLevel)level);
    check(registered == 1 && method_count == 6, "class and methods registered");

    Variant ret, one = {GDEXTENSION_VARIANT_TYPE_INT, 1, 0}, text = {GDEXTENSION_VARIANT_TYPE_STRING, 0, 0};
    check(class_info.create_instance_func(class_info.class_userdata, 0) != NULL, "instance created");
    GDExtensionClassInstancePtr first = last_instance;
    check(call("answer", first, NULL, &ret).error == GDEXTENSION_CALL_OK && ret.value == 42, "method returns 42");
    check(call("add", first, &one, &ret).error == GDEXTENSION_CALL_OK && ret.value == 2, "argument converted");
    check(call("add", first, NULL, &ret).error == GDEXTENSION_CALL_ERROR_TOO_FEW_ARGUMENTS, "missing argument refused");
    check(call("add", first, &text, &ret).error == GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT, "wrong type refused");

    check(call("trap", first, NULL, &ret).error == GDEXTENSION_CALL_ERROR_INVALID_METHOD && last_trap() == 1,
          "trap stops at the boundary");
    check(call("answer", first, NULL, &ret).error == GDEXTENSION_CALL_OK && last_trap() == 0, "usable after a trap");

    check(typed("answer", first, 0) == 42 && typed("add", first, 41) == 42 && typed("ready_count", first, 0) == 0, "typed calls");
    check(typed("trap", first, 0) == 0 && last_trap() == 1 && typed("answer", first, 0) == 42 && last_trap() == 0,
          "trap in a typed call gives 0");
    errors = 0;
    nested = first;
    GDExtensionCallErrorType outer = call("trap", first, NULL, &ret).error;
    check(nested_ok && errors == 1, "callbacks inside a callback");
    check(outer == GDEXTENSION_CALL_ERROR_INVALID_METHOD && last_trap() == 1, "outer callback still guarded after them");
    errors = 0;
    int64_t slot = (int64_t)(size_t)first;
    RUN(from_thread, &slot);
    check(slot == 0 && errors == 1, "typed call from another thread refused");

    uint64_t ready;
    new_name(&ready, "_ready", 0);
    void *data = class_info.get_virtual_call_data_func(class_info.class_userdata, &ready, 3218959716);
    check(data && !class_info.get_virtual_call_data_func(class_info.class_userdata, &ready, 1), "_ready matched by name and hash");
    class_info.call_virtual_with_data_func(first, &ready, data, NULL, NULL);
    check(call("ready_count", first, NULL, &ret).error == GDEXTENSION_CALL_OK && ret.value == 1, "_ready reaches the instance");
    free_name(&ready);

    class_info.free_instance_func(class_info.class_userdata, first);
    errors = 0;
    check(call("answer", first, NULL, &ret).error == GDEXTENSION_CALL_ERROR_INSTANCE_IS_NULL, "freed handle refused");
    class_info.create_instance_func(class_info.class_userdata, 0);
    GDExtensionClassInstancePtr second = last_instance;
    check(second != first && call("answer", first, NULL, &ret).error == GDEXTENSION_CALL_ERROR_INSTANCE_IS_NULL,
          "old handle refused after its slot is reused");
    check(call("answer", (void *)~(size_t)0, NULL, &ret).error == GDEXTENSION_CALL_ERROR_INSTANCE_IS_NULL &&
          call("answer", NULL, NULL, &ret).error == GDEXTENSION_CALL_ERROR_INSTANCE_IS_NULL, "made-up handles refused");
    int before = errors;
    check(typed("answer", first, 0) == 0 && typed("answer", (void *)~(size_t)0, 0) == 0 && typed("add", NULL, 1) == 0 &&
          typed("answer", second, 0) == 42 && errors == before + 3, "typed calls refuse the same handles");
    errors = before;
    class_info.free_instance_func(class_info.class_userdata, first);
    class_info.call_virtual_with_data_func(first, &ready, data, NULL, NULL);
    check(errors == 6 && call("live_count", second, NULL, &ret).error == GDEXTENSION_CALL_OK && ret.value == 1,
          "double free refused and every misuse reported");
    class_info.free_instance_func(class_info.class_userdata, second);

    errors = 0;
    for (int level = 3; level >= 0; level--) init.deinitialize(init.userdata, (GDExtensionInitializationLevel)level);
    check(registered == 0 && errors == 0, "class unregistered");
    /* Eight bytes stay, so the library can tell that it was shut down. */
    check(blocks == 1 && names == 0, "every other block and name released");
    for (int level = 3; level >= 0; level--) init.deinitialize(init.userdata, (GDExtensionInitializationLevel)level);
    for (int level = 0; level <= 3; level++) init.initialize(init.userdata, (GDExtensionInitializationLevel)level);
    check(registered == 0 && errors == 0 && blocks == 1 && names == 0 && last_trap() == 0, "shutting down twice, or starting after that, does nothing");
    check(entry(get_proc, &token, &init) == 1, "a new start works");
    for (int level = 0; level <= 3; level++) init.initialize(init.userdata, (GDExtensionInitializationLevel)level);
    for (int level = 3; level >= 0; level--) init.deinitialize(init.userdata, (GDExtensionInitializationLevel)level);
    check(registered == 0 && errors == 0 && blocks == 2 && names == 0, "and stops again");
    check(CLOSE(library) && last_trap() == 0, "library stays mapped after it is closed");

    printf("harness: %d checks, %d failures\n", checks, failures);
    return failures != 0;
}
