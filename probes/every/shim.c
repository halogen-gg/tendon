#define _CRT_SECURE_NO_WARNINGS
/* Stands between Godot and a Blood library. Passes Godot's functions on, but keeps the library's classes to itself
 * and hands their callbacks to a script, which can then call any of them the way Godot would. The library's
 * objects are plain ones, so classes that replace a part of the engine are safe to make. */
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

#include "gdextension_interface.h"

#ifdef _WIN32
#include <windows.h>
#define THREAD DWORD WINAPI
#define EXPORT __declspec(dllexport)
#define OPEN(p) ((void *)LoadLibraryA(p))
#define FIND(l, s) ((void *)GetProcAddress((HMODULE)(l), s))
#define INNER "every%d.dll"
#else
#include <dlfcn.h>
#include <pthread.h>
#define THREAD void *
#define EXPORT __attribute__((visibility("default")))
#define OPEN(p) dlopen(p, RTLD_NOW | RTLD_LOCAL)
#define FIND(l, s) dlsym(l, s)
#define INNER "libevery%d.so"
#endif

#define CLASSES 256
#define LIBRARIES 64
#define ARGUMENTS 16
#define ROOM 4096
typedef struct { _Alignas(16) char bytes[64]; } Cell;

/* Kinds of arguments and results that no Variant has. The same numbers as in tools/every.py. */
enum { BYTES = -3, SPACE = -6, LATER = -7, GLYPHS = -8, USED = -9, APART = 1000 };

static GDExtensionInterfaceGetProcAddress real;
static GDExtensionClassLibraryPtr library;
static GDExtensionInitialization inner[LIBRARIES];
static int inner_count;
static struct { uint64_t name; GDExtensionClassCreationInfo6 info; } classes[CLASSES];
static int class_count, registered;
static GDExtensionClassInstancePtr last_handle;
static uint64_t object_name, probe_name, run_name, mutex_name, counted_name;

#define NEED(type, name) ((GDExtensionInterface##type)real(#name))

static void add_class(GDExtensionClassLibraryPtr l, GDExtensionConstStringNamePtr n, GDExtensionConstStringNamePtr p, const GDExtensionClassCreationInfo6 *info) {
    (void)l, (void)p;
    /* Equal names are the same word. */
    if (class_count < CLASSES) classes[class_count].name = *(const uint64_t *)n, classes[class_count++].info = *info;
    registered++;
}
static void remove_class(GDExtensionClassLibraryPtr l, GDExtensionConstStringNamePtr n) { (void)l, (void)n; registered--; }
static void plugin(GDExtensionConstStringNamePtr n) { (void)n; }
static GDExtensionObjectPtr construct(GDExtensionConstStringNamePtr n) {
    /* These two the runtime makes for itself. */
    uint64_t name = *(const uint64_t *)n;
    return NEED(ClassdbConstructObject3, classdb_construct_object3)(name == mutex_name || name == counted_name ? n : &object_name);
}
static void set_instance(GDExtensionObjectPtr o, GDExtensionConstStringNamePtr n, GDExtensionClassInstancePtr handle) { (void)o, (void)n; last_handle = handle; }

static GDExtensionInterfaceFunctionPtr find(const char *name) {
    if (!strcmp(name, "classdb_register_extension_class6")) return (GDExtensionInterfaceFunctionPtr)add_class;
    if (!strcmp(name, "classdb_unregister_extension_class")) return (GDExtensionInterfaceFunctionPtr)remove_class;
    if (!strcmp(name, "editor_add_plugin") || !strcmp(name, "editor_remove_plugin")) return (GDExtensionInterfaceFunctionPtr)plugin;
    if (!strcmp(name, "classdb_construct_object3")) return (GDExtensionInterfaceFunctionPtr)construct;
    if (!strcmp(name, "object_set_instance")) return (GDExtensionInterfaceFunctionPtr)set_instance;
    return real(name);
}

static uint64_t name_of(GDExtensionConstVariantPtr v) {
    uint64_t out = 0;
    NEED(GetVariantToTypeConstructor, get_variant_to_type_constructor)(GDEXTENSION_VARIANT_TYPE_STRING_NAME)(&out, (GDExtensionVariantPtr)v);
    return out;
}
static int64_t whole(GDExtensionConstVariantPtr v) {
    int64_t out = 0;
    NEED(GetVariantToTypeConstructor, get_variant_to_type_constructor)(GDEXTENSION_VARIANT_TYPE_INT)(&out, (GDExtensionVariantPtr)v);
    return out;
}

/* One call, maybe on a thread of its own. */
typedef struct { const GDExtensionClassCreationInfo6 *info; GDExtensionClassInstancePtr handle; uint64_t *name; void *found; const GDExtensionConstTypePtr *given; void *out; } Call;
static THREAD call(void *data) {
    Call *c = data;
    c->info->call_virtual_with_data_func(c->handle, c->name, c->found, c->given, c->out);
    return 0;
}
static void call_apart(Call *c) {
#ifdef _WIN32
    HANDLE t = CreateThread(NULL, 0, call, c, 0, NULL);
    WaitForSingleObject(t, INFINITE);
    CloseHandle(t);
#else
    pthread_t t;
    if (pthread_create(&t, NULL, call, c) == 0) pthread_join(t, NULL);
#endif
}

/* A PackedByteArray in a Variant. */
static void bytes_to_variant(void *variant, const void *from, int64_t size) {
    Cell array;
    memset(&array, 0, sizeof array);
    NEED(VariantGetPtrConstructor, variant_get_ptr_constructor)(GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY, 0)(&array, NULL);
    uint64_t resize = 0;
    int64_t result = 0;
    NEED(StringNameNewWithLatin1Chars, string_name_new_with_latin1_chars)(&resize, "resize", false);
    GDExtensionConstTypePtr args[] = {&size};
    NEED(VariantGetPtrBuiltinMethod, variant_get_ptr_builtin_method)(GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY, &resize, 848867239)(&array, args, &result, 1);
    NEED(VariantGetPtrDestructor, variant_get_ptr_destructor)(GDEXTENSION_VARIANT_TYPE_STRING_NAME)(&resize);
    if (size > 0) memcpy(NEED(PackedByteArrayOperatorIndex, packed_byte_array_operator_index)(&array, 0), from, (size_t)size);
    NEED(GetVariantFromTypeConstructor, get_variant_from_type_constructor)(GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY)(variant, &array);
    NEED(VariantGetPtrDestructor, variant_get_ptr_destructor)(GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY)(&array);
}
static void bytes_from_variant(GDExtensionConstVariantPtr v, char *to) {
    Cell array;
    memset(&array, 0, sizeof array);
    NEED(GetVariantToTypeConstructor, get_variant_to_type_constructor)(GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY)(&array, (GDExtensionVariantPtr)v);
    uint64_t name = 0;
    int64_t size = 0;
    NEED(StringNameNewWithLatin1Chars, string_name_new_with_latin1_chars)(&name, "size", false);
    NEED(VariantGetPtrBuiltinMethod, variant_get_ptr_builtin_method)(GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY, &name, 3173160232)(&array, NULL, &size, 0);
    NEED(VariantGetPtrDestructor, variant_get_ptr_destructor)(GDEXTENSION_VARIANT_TYPE_STRING_NAME)(&name);
    if (size > 0 && size <= ROOM) memcpy(to, NEED(PackedByteArrayOperatorIndexConst, packed_byte_array_operator_index_const)(&array, 0), (size_t)size);
    NEED(VariantGetPtrDestructor, variant_get_ptr_destructor)(GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY)(&array);
}

/* run(class, method, hash, kind of result, then a kind and a value for each argument). The result comes in an array, with
 * the object the call was made on, and then what is in each room. A kind of -1 is nothing, -2 a Variant, and `enum`
 * has the others. An unknown method gives nothing. */
static void run(void *data, GDExtensionClassInstancePtr on, const GDExtensionConstVariantPtr *args, GDExtensionInt count, GDExtensionVariantPtr ret, GDExtensionCallError *error) {
    (void)data, (void)on;
    error->error = GDEXTENSION_CALL_OK;
    if (count < 4 || count > 4 + 2 * ARGUMENTS) return;
    int64_t kind = whole(args[3]);
    bool apart = kind >= APART / 2;
    if (apart) kind -= APART;
    uint64_t class_name = name_of(args[0]), name = name_of(args[1]);
    const GDExtensionClassCreationInfo6 *info = NULL;
    for (int i = 0; i < class_count; i++)
        if (classes[i].name == class_name) info = &classes[i].info;
    void *found = info == NULL ? NULL : info->get_virtual_call_data_func(info->class_userdata, &name, (uint32_t)whole(args[2]));
    if (found) {
        GDExtensionObjectPtr object = info->create_instance_func(info->class_userdata, true);
        GDExtensionClassInstancePtr handle = last_handle;
        static Cell cells[ARGUMENTS], out, found_rooms[ARGUMENTS];
        static _Alignas(16) char rooms[ARGUMENTS][ROOM];
        int64_t sizes[ARGUMENTS] = {0};
        int room_count = 0;
        GDExtensionConstTypePtr given[ARGUMENTS] = {0};
        int number = (int)(count - 4) / 2;
        for (int i = 0; i < number; i++) {
            int64_t type = whole(args[4 + 2 * i]);
            GDExtensionConstVariantPtr value = args[5 + 2 * i];
            given[i] = type == -2 ? (GDExtensionConstTypePtr)value : &cells[i];
            memset(&cells[i], 0, sizeof cells[i]);
            if (type <= BYTES) {
                /* Room for nothing is no pointer at all. */
                sizes[i] = type == BYTES ? 1 : whole(value);
                memset(rooms[i], type == USED ? 0xEE : 0, ROOM);
                if (type == BYTES) bytes_from_variant(value, rooms[i]);
                *(void **)&cells[i] = sizes[i] > 0 && sizes[i] <= ROOM ? rooms[i] : NULL;
            }
            if (type >= 0) NEED(GetVariantToTypeConstructor, get_variant_to_type_constructor)((GDExtensionVariantType)type)(&cells[i], (GDExtensionVariantPtr)value);
        }
        memset(&out, 0, sizeof out);
        if (kind == -2) NEED(VariantNewNil, variant_new_nil)(&out);
        GDExtensionPtrDestructor drop = kind > 0 ? NEED(VariantGetPtrDestructor, variant_get_ptr_destructor)((GDExtensionVariantType)kind) : NULL;
        if (drop) NEED(VariantGetPtrConstructor, variant_get_ptr_constructor)((GDExtensionVariantType)kind, 0)(&out, NULL);
        Call one = {info, handle, &name, found, given, &out};
        if (apart) call_apart(&one); else call(&one);
        /* Addresses differ each time, so known ones become fixed numbers. */
        uint64_t text = 0, id = NEED(ObjectGetInstanceId, object_get_instance_id)(object);
        NEED(StringNameNewWithLatin1Chars, string_name_new_with_latin1_chars)(&text, "every", false);
        for (int i = 0; i < number; i++) {
            int64_t type = whole(args[4 + 2 * i]);
            if (type != SPACE && type != USED && type != LATER) continue;
            char *room = rooms[i];
            if (type == LATER) {
                bytes_to_variant(&found_rooms[room_count++], *(void **)room, sizes[i] > 0 ? *(int32_t *)rooms[i + 1] : 0);
                continue;
            }
            for (int64_t at = 0; at + 8 <= sizes[i]; at += 8) {
                uint64_t word;
                memcpy(&word, room + at, 8);
                if (word == text) NEED(VariantGetPtrDestructor, variant_get_ptr_destructor)(GDEXTENSION_VARIANT_TYPE_STRING_NAME)(&word), word = 0x5A;
                else if (word == (uint64_t)(uintptr_t)object) word = 0xADD;
                else if (word == id) word = 0x1D;
                memcpy(room + at, &word, 8);
            }
            bytes_to_variant(&found_rooms[room_count++], room, sizes[i]);
        }
        NEED(VariantGetPtrDestructor, variant_get_ptr_destructor)(GDEXTENSION_VARIANT_TYPE_STRING_NAME)(&text);
        for (int i = 0; i < number; i++) {
            int64_t type = whole(args[4 + 2 * i]);
            GDExtensionPtrDestructor done = type > 0 ? NEED(VariantGetPtrDestructor, variant_get_ptr_destructor)((GDExtensionVariantType)type) : NULL;
            if (done) done(&cells[i]);
        }
        Cell result;
        if (kind == -2) NEED(VariantNewCopy, variant_new_copy)(&result, &out);
        else if (kind > 0) NEED(GetVariantFromTypeConstructor, get_variant_from_type_constructor)((GDExtensionVariantType)kind)(&result, &out);
        else if (kind == GLYPHS) bytes_to_variant(&result, *(void **)&out, *(void **)&out ? 96 : 0);
        else NEED(VariantNewNil, variant_new_nil)(&result);
        if (kind == GDEXTENSION_VARIANT_TYPE_OBJECT && *(void **)&out == object) *(uint64_t *)&out = 0;
        if (drop) drop(&out);
        if (kind == -2) NEED(VariantDestroy, variant_destroy)(&out);
        /* The script compares while the object still lives, and frees it itself. */
        Cell made;
        GDExtensionObjectPtr mine = object;
        NEED(GetVariantFromTypeConstructor, get_variant_from_type_constructor)(GDEXTENSION_VARIANT_TYPE_OBJECT)(&made, &mine);
        GDExtensionConstVariantPtr all[2 + ARGUMENTS] = {&result, &made};
        for (int i = 0; i < room_count; i++) all[2 + i] = &found_rooms[i];
        uint64_t list = 0;
        NEED(VariantGetPtrConstructor, variant_get_ptr_constructor)(GDEXTENSION_VARIANT_TYPE_ARRAY, 0)(&list, NULL);
        Cell array, ignored;
        NEED(VariantDestroy, variant_destroy)(ret);
        NEED(GetVariantFromTypeConstructor, get_variant_from_type_constructor)(GDEXTENSION_VARIANT_TYPE_ARRAY)(&array, &list);
        uint64_t append = 0;
        NEED(StringNameNewWithLatin1Chars, string_name_new_with_latin1_chars)(&append, "append", false);
        for (int i = 0; i < 2 + room_count; i++) {
            GDExtensionCallError status;
            NEED(VariantCall, variant_call)(&array, &append, &all[i], 1, &ignored, &status);
            NEED(VariantDestroy, variant_destroy)(&ignored);
        }
        NEED(VariantGetPtrDestructor, variant_get_ptr_destructor)(GDEXTENSION_VARIANT_TYPE_STRING_NAME)(&append);
        NEED(VariantGetPtrDestructor, variant_get_ptr_destructor)(GDEXTENSION_VARIANT_TYPE_ARRAY)(&list);
        for (int i = 0; i < room_count; i++) NEED(VariantDestroy, variant_destroy)(&found_rooms[i]);
        NEED(VariantDestroy, variant_destroy)(&result);
        NEED(VariantDestroy, variant_destroy)(&made);
        NEED(VariantNewCopy, variant_new_copy)(ret, &array);
        NEED(VariantDestroy, variant_destroy)(&array);
        info->free_instance_func(info->class_userdata, handle);
    }
    GDExtensionPtrDestructor forget = NEED(VariantGetPtrDestructor, variant_get_ptr_destructor)(GDEXTENSION_VARIANT_TYPE_STRING_NAME);
    forget(&name), forget(&class_name);
}

static GDExtensionObjectPtr make_probe(void *data, GDExtensionBool notify) {
    (void)data, (void)notify;
    GDExtensionObjectPtr o = NEED(ClassdbConstructObject3, classdb_construct_object3)(&object_name);
    NEED(ObjectSetInstance, object_set_instance)(o, &probe_name, o);
    return o;
}
static void free_probe(void *data, GDExtensionClassInstancePtr on) { (void)data, (void)on; }

static void initialize(void *data, GDExtensionInitializationLevel level) {
    (void)data;
    for (int i = 0; i < inner_count; i++) inner[i].initialize(inner[i].userdata, level);
    if (level != GDEXTENSION_INITIALIZATION_SCENE) return;
    /* There may be no editor, but its classes are wanted too. */
    for (int i = 0; i < inner_count; i++) inner[i].initialize(inner[i].userdata, GDEXTENSION_INITIALIZATION_EDITOR);
    GDExtensionInterfaceStringNameNewWithLatin1Chars name = NEED(StringNameNewWithLatin1Chars, string_name_new_with_latin1_chars);
    name(&object_name, "Object", false), name(&probe_name, "TendonEvery", false), name(&run_name, "run", false);
    name(&mutex_name, "Mutex", false), name(&counted_name, "RefCounted", false);
    GDExtensionClassCreationInfo6 info = {.is_exposed = true, .create_instance_func = make_probe, .free_instance_func = free_probe};
    NEED(ClassdbRegisterExtensionClass6, classdb_register_extension_class6)(library, &probe_name, &object_name, &info);
    static uint64_t empty_name, empty_text;
    name(&empty_name, "", false);
    NEED(StringNewWithUtf8Chars, string_new_with_utf8_chars)(&empty_text, "");
    GDExtensionPropertyInfo result = {GDEXTENSION_VARIANT_TYPE_NIL, &empty_name, &empty_name, 0, &empty_text, 131078};
    GDExtensionClassMethodInfo method = {.name = &run_name, .call_func = run, .method_flags = GDEXTENSION_METHOD_FLAGS_DEFAULT | GDEXTENSION_METHOD_FLAG_VARARG,
                                         .has_return_value = true, .return_value_info = &result};
    NEED(ClassdbRegisterExtensionClassMethod, classdb_register_extension_class_method)(library, &probe_name, &method);
    GDExtensionPtrDestructor drop = NEED(VariantGetPtrDestructor, variant_get_ptr_destructor)(GDEXTENSION_VARIANT_TYPE_STRING);
    drop(&empty_text);
}

static void deinitialize(void *data, GDExtensionInitializationLevel level) {
    (void)data;
    if (level == GDEXTENSION_INITIALIZATION_SCENE) {
        NEED(ClassdbUnregisterExtensionClass, classdb_unregister_extension_class)(library, &probe_name);
        GDExtensionPtrDestructor drop = NEED(VariantGetPtrDestructor, variant_get_ptr_destructor)(GDEXTENSION_VARIANT_TYPE_STRING_NAME);
        drop(&object_name), drop(&probe_name), drop(&run_name), drop(&mutex_name), drop(&counted_name);
        for (int i = 0; i < inner_count; i++) inner[i].deinitialize(inner[i].userdata, GDEXTENSION_INITIALIZATION_EDITOR);
    }
    if (level != GDEXTENSION_INITIALIZATION_EDITOR)
        for (int i = 0; i < inner_count; i++) inner[i].deinitialize(inner[i].userdata, level);
    if (level == GDEXTENSION_INITIALIZATION_SCENE && registered != 0)
        NEED(PrintError, print_error)("Some classes were not unregistered", "deinitialize", "shim.c", 0, false);
}

EXPORT GDExtensionBool shim_entry(GDExtensionInterfaceGetProcAddress get, GDExtensionClassLibraryPtr l, GDExtensionInitialization *out) {
    real = get, library = l;
    uint64_t path = 0;
    char text[2048];
    NEED(GetLibraryPath, get_library_path)(l, &path);
    GDExtensionInt size = NEED(StringToUtf8Chars, string_to_utf8_chars)(&path, text, sizeof text - 32);
    text[size < 0 ? 0 : size] = 0;
    NEED(VariantGetPtrDestructor, variant_get_ptr_destructor)(GDEXTENSION_VARIANT_TYPE_STRING)(&path);
    char *end = text;
    for (char *c = text; *c; c++) if (*c == '/' || *c == '\\') end = c + 1;
    while (inner_count < LIBRARIES) {
        snprintf(end, 32, INNER, inner_count);
        void *blood = OPEN(text);
        if (!blood) break;
        GDExtensionInitializationFunction entry = (GDExtensionInitializationFunction)FIND(blood, "tendon_entry");
        if (!entry || !entry(find, l, &inner[inner_count++])) return false;
    }
    if (inner_count == 0) return false;
    *out = (GDExtensionInitialization){GDEXTENSION_INITIALIZATION_CORE, NULL, initialize, deinitialize};
    return true;
}
