/* The same extension as swarm.blood, in plain C on Godot's own header: same data layout, same
 * arithmetic, same checks. With -DUNCHECKED it drops the handle and thread checks, which is how most
 * C extensions are written. Neither version survives a bug the way the Blood one does. */
#include <math.h>
#include <stdint.h>

#include "gdextension_interface.h"

#ifdef _WIN32
#define EXPORT __declspec(dllexport)
#define THREAD_ID() ((uint64_t)GetCurrentThreadId())
__declspec(dllimport) unsigned long GetCurrentThreadId(void);
#else
#include <pthread.h>
#define EXPORT __attribute__((visibility("default")))
#define THREAD_ID() ((uint64_t)pthread_self())
#endif

#define FUNCTIONS(X)                                                                          \
    X(VariantGetPtrDestructor, variant_get_ptr_destructor)                                    \
    X(StringNameNewWithLatin1Chars, string_name_new_with_latin1_chars)                        \
    X(StringNewWithUtf8Chars, string_new_with_utf8_chars)                                     \
    X(ObjectSetInstance, object_set_instance)                                                 \
    X(ObjectMethodBindPtrcall, object_method_bind_ptrcall)                                    \
    X(ObjectDestroy, object_destroy)                                                          \
    X(ClassdbConstructObject3, classdb_construct_object3)                                     \
    X(ClassdbGetMethodBind, classdb_get_method_bind)                                          \
    X(ClassdbRegisterExtensionClass6, classdb_register_extension_class6)                      \
    X(ClassdbRegisterExtensionClassMethod, classdb_register_extension_class_method)           \
    X(ClassdbUnregisterExtensionClass, classdb_unregister_extension_class)

#define DECLARE(type, name) static GDExtensionInterface##type name;
FUNCTIONS(DECLARE)

typedef uint64_t StringName;
typedef struct { float x, y; } Vec2;
typedef struct { uint32_t generation, next; } Slot;

enum { RESTART, MOVE_ALL, UPDATE_ALL, PUBLISH, LIVE_COUNT, METHODS };
enum { CLASS, PARENT, PROCESS, EMPTY, ARGUMENT, OBJECT, NOTIFICATION, SET_POSITION, FIRST_METHOD, NAMES = FIRST_METHOD + METHODS };
static const char *const TEXT[NAMES] = {"TendonMover", "Node2D", "_process", "", "value", "Object", "notification", "set_position",
                                        "restart", "move_all", "update_all", "publish", "live_count"};
#define CAPACITY 16384
#define IN_USE UINT32_MAX
static const float WIDTH = 1280, HEIGHT = 720, DRAG = 0.995f;
static const double PULL = 300;

static GDExtensionClassLibraryPtr library;
static StringName names[NAMES];
static GDExtensionMethodBindPtr notification_bind, set_position_bind;
static uint64_t main_thread;
static uint32_t free_slot, live;
static Slot slots[CAPACITY];
static GDExtensionObjectPtr objects[CAPACITY];
static Vec2 positions[CAPACITY], velocities[CAPACITY];

/* Index of a live instance, or -1. */
static int64_t find(GDExtensionClassInstancePtr instance) {
    uint64_t handle = (uint64_t)instance;
    uint32_t low = (uint32_t)handle;
#ifndef UNCHECKED
    if (main_thread != THREAD_ID() || low == 0 || low > CAPACITY) return -1;
    if (slots[low - 1].next != IN_USE || slots[low - 1].generation != handle >> 32) return -1;
#endif
    return (int64_t)low - 1;
}

static GDExtensionObjectPtr create(void *userdata, GDExtensionBool notify) {
    (void)userdata;
    if (main_thread != THREAD_ID() || free_slot == 0) return NULL;
    GDExtensionObjectPtr object = classdb_construct_object3(&names[PARENT]);
    uint32_t taken = free_slot, index = taken - 1;
    free_slot = slots[index].next;
    slots[index].next = IN_USE;
    objects[index] = object;
    positions[index] = velocities[index] = (Vec2){0, 0};
    live++;
    object_set_instance(object, &names[CLASS], (void *)((uint64_t)slots[index].generation << 32 | taken));
    if (notify) {
        int64_t what = 0;
        GDExtensionBool reversed = 0;
        GDExtensionConstTypePtr args[] = {&what, &reversed};
        object_method_bind_ptrcall(notification_bind, object, args, NULL);
    }
    return object;
}

static void release(void *userdata, GDExtensionClassInstancePtr instance) {
    (void)userdata;
    int64_t index = find(instance);
    if (index < 0) return;
    slots[index] = (Slot){slots[index].generation + 1 ? slots[index].generation + 1 : 1, free_slot};
    objects[index] = NULL;
    free_slot = (uint32_t)index + 1;
    live--;
}

static void *get_virtual(void *userdata, GDExtensionConstStringNamePtr name, uint32_t hash) {
    (void)userdata;
    return hash == 373806689 && *(const StringName *)name == names[PROCESS] ? names : NULL;
}

static void advance(int64_t i, double delta64) {
    const float pull = (float)(PULL * delta64), delta = (float)delta64;
    Vec2 pos = positions[i], vel = velocities[i];
    float dx = WIDTH * 0.5f - pos.x, dy = HEIGHT * 0.5f - pos.y;
    float square = dx * dx + dy * dy;
    if (square != 0) {
        float length = sqrtf(square);
        dx /= length;
        dy /= length;
    }
    vel.x = (vel.x + dx * pull) * DRAG;
    vel.y = (vel.y + dy * pull) * DRAG;
    pos.x += vel.x * delta;
    pos.y += vel.y * delta;
    if (pos.x < 0) pos.x = 0, vel.x = -vel.x;
    else if (pos.x > WIDTH) pos.x = WIDTH, vel.x = -vel.x;
    if (pos.y < 0) pos.y = 0, vel.y = -vel.y;
    else if (pos.y > HEIGHT) pos.y = HEIGHT, vel.y = -vel.y;
    positions[i] = pos;
    velocities[i] = vel;
}

static void place(int64_t i) {
    GDExtensionConstTypePtr args[] = {&positions[i]};
    object_method_bind_ptrcall(set_position_bind, objects[i], args, NULL);
}

static void call_virtual(GDExtensionClassInstancePtr instance, GDExtensionConstStringNamePtr name, void *userdata,
                         const GDExtensionConstTypePtr *args, GDExtensionTypePtr ret) {
    (void)name, (void)userdata, (void)ret;
    int64_t index = find(instance);
    if (index < 0) return;
    advance(index, *(const double *)args[0]);
    place(index);
}

static int64_t each(int64_t id, double delta) {
    int64_t count = 0;
    for (int64_t i = 0; i < CAPACITY; i++) {
        if (!objects[i]) continue;
        if (id != PUBLISH) advance(i, delta);
        if (id != UPDATE_ALL) place(i);
        count++;
    }
    return count;
}

static void ptrcall(void *userdata, GDExtensionClassInstancePtr instance, const GDExtensionConstTypePtr *args,
                    GDExtensionTypePtr ret) {
    int64_t id = (int64_t)userdata, index = find(instance), *out = ret;
    *out = 0;
    if (index < 0) return;
    if (id == LIVE_COUNT) {
        *out = live;
    } else if (id == RESTART) {
        int64_t n = *(const int64_t *)args[0];
        positions[index] = (Vec2){(float)(n * 7919 % 1280), (float)(n * 104729 % 720)};
        velocities[index] = (Vec2){(float)(n * 31 % 201 - 100), (float)(n * 17 % 201 - 100)};
        place(index);
        *out = 1;
    } else {
        *out = each(id, id == PUBLISH ? 0 : *(const double *)args[0]);
    }
}

static void initialize(void *userdata, GDExtensionInitializationLevel level) {
    (void)userdata;
    if (level != GDEXTENSION_INITIALIZATION_SCENE) return;
    for (int i = 0; i < NAMES; i++) string_name_new_with_latin1_chars(&names[i], TEXT[i], 0);
    notification_bind = classdb_get_method_bind(&names[OBJECT], &names[NOTIFICATION], 4023243586);
    set_position_bind = classdb_get_method_bind(&names[PARENT], &names[SET_POSITION], 743155724);
    for (uint32_t i = 0; i < CAPACITY; i++) slots[i] = (Slot){1, i + 1 < CAPACITY ? i + 2 : 0};
    free_slot = 1;

    GDExtensionClassCreationInfo6 info = {0};
    info.is_exposed = 1;
    info.create_instance_func = create;
    info.free_instance_func = release;
    info.get_virtual_call_data_func = get_virtual;
    info.call_virtual_with_data_func = call_virtual;
    classdb_register_extension_class6(library, &names[CLASS], &names[PARENT], &info);

    uint64_t hint;
    string_new_with_utf8_chars(&hint, "");
    GDExtensionPropertyInfo result = {GDEXTENSION_VARIANT_TYPE_INT, &names[EMPTY], &names[EMPTY], 0, &hint, 6};
    for (int64_t id = 0; id < METHODS; id++) {
        GDExtensionPropertyInfo argument = result;
        argument.name = &names[ARGUMENT];
        argument.type = id == RESTART ? GDEXTENSION_VARIANT_TYPE_INT : GDEXTENSION_VARIANT_TYPE_FLOAT;
        GDExtensionClassMethodArgumentMetadata meta =
            id == RESTART ? GDEXTENSION_METHOD_ARGUMENT_METADATA_INT_IS_INT64 : GDEXTENSION_METHOD_ARGUMENT_METADATA_REAL_IS_DOUBLE;
        GDExtensionClassMethodInfo m = {0};
        m.name = &names[FIRST_METHOD + id];
        m.method_userdata = (void *)id;
        m.ptrcall_func = ptrcall;
        m.method_flags = GDEXTENSION_METHOD_FLAGS_DEFAULT;
        m.has_return_value = 1;
        m.return_value_info = &result;
        m.return_value_metadata = GDEXTENSION_METHOD_ARGUMENT_METADATA_INT_IS_INT64;
        m.argument_count = id <= UPDATE_ALL;
        m.arguments_info = &argument;
        m.arguments_metadata = &meta;
        classdb_register_extension_class_method(library, &names[CLASS], &m);
    }
    variant_get_ptr_destructor(GDEXTENSION_VARIANT_TYPE_STRING)(&hint);
}

static void deinitialize(void *userdata, GDExtensionInitializationLevel level) {
    (void)userdata;
    if (level != GDEXTENSION_INITIALIZATION_SCENE) return;
    classdb_unregister_extension_class(library, &names[CLASS]);
    GDExtensionPtrDestructor destroy = variant_get_ptr_destructor(GDEXTENSION_VARIANT_TYPE_STRING_NAME);
    for (int i = 0; i < NAMES; i++) destroy(&names[i]);
}

EXPORT GDExtensionBool tendon_entry(GDExtensionInterfaceGetProcAddress get_proc_address, GDExtensionClassLibraryPtr p_library,
                                    GDExtensionInitialization *r_initialization) {
#define LOAD(type, name) \
    if (!(name = (GDExtensionInterface##type)get_proc_address(#name))) return 0;
    FUNCTIONS(LOAD)
    library = p_library;
    main_thread = THREAD_ID();
    *r_initialization = (GDExtensionInitialization){GDEXTENSION_INITIALIZATION_SCENE, NULL, initialize, deinitialize};
    return 1;
}
