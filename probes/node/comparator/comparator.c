/* The same extension as node_probe.blood, in plain C on Godot's own header. It is the baseline for
 * timing, and the control when something goes wrong: if this fails too, Blood is not the cause. */
#include <stdbool.h>
#include <stdint.h>
#include <string.h>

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
    X(MemAlloc2, mem_alloc2)                                                                  \
    X(MemFree2, mem_free2)                                                                    \
    X(MemRealloc2, mem_realloc2)                                                              \
    X(VariantGetType, variant_get_type)                                                       \
    X(GetVariantFromTypeConstructor, get_variant_from_type_constructor)                       \
    X(GetVariantToTypeConstructor, get_variant_to_type_constructor)                           \
    X(VariantGetPtrDestructor, variant_get_ptr_destructor)                                    \
    X(StringNameNewWithLatin1Chars, string_name_new_with_latin1_chars)                        \
    X(StringNewWithUtf8Chars, string_new_with_utf8_chars)                                     \
    X(ObjectSetInstance, object_set_instance)                                                 \
    X(ObjectMethodBindPtrcall, object_method_bind_ptrcall)                                    \
    X(ClassdbConstructObject3, classdb_construct_object3)                                     \
    X(ClassdbGetMethodBind, classdb_get_method_bind)                                          \
    X(ClassdbRegisterExtensionClass6, classdb_register_extension_class6)                      \
    X(ClassdbRegisterExtensionClassMethod, classdb_register_extension_class_method)           \
    X(ClassdbRegisterExtensionClassProperty, classdb_register_extension_class_property)       \
    X(ClassdbUnregisterExtensionClass, classdb_unregister_extension_class)

#define DECLARE(type, name) static GDExtensionInterface##type name;
FUNCTIONS(DECLARE)

typedef uint64_t StringName;
typedef struct {
    uint32_t generation, next;
    GDExtensionObjectPtr object;
    int64_t value;
} Slot;

enum { ANSWER, READY_COUNT, ADD, LIVE_COUNT = 4, GET_VALUE = 6, SET_VALUE, METHODS };
#define TAKES_INT(id) ((id) == ADD || (id) == SET_VALUE)
static const char *const METHOD_NAMES[METHODS] = {"answer", "ready_count", "add", "", "live_count", "", "get_value", "set_value"};
#define IN_USE UINT32_MAX

static GDExtensionClassLibraryPtr library;
static StringName class_name, parent_name, ready_name, empty_name, amount_name, object_name, notification_name, value_name;
static StringName method_names[METHODS];
static GDExtensionMethodBindPtr notification_bind;
static GDExtensionVariantFromTypeConstructorFunc int_to_variant;
static GDExtensionTypeFromVariantConstructorFunc variant_to_int;
static uint64_t main_thread;
static Slot *slots;
static uint32_t capacity, free_slot, live;

static Slot *find(GDExtensionClassInstancePtr instance) {
    uint64_t handle = (uint64_t)instance;
    uint32_t low = (uint32_t)handle;
    if (low == 0 || low > capacity) return NULL;
    Slot *s = &slots[low - 1];
    return s->next == IN_USE && s->generation == handle >> 32 ? s : NULL;
}

static GDExtensionObjectPtr create(void *userdata, GDExtensionBool notify) {
    (void)userdata;
    if (main_thread != THREAD_ID()) return NULL;
    GDExtensionObjectPtr object = classdb_construct_object3(&parent_name);
    if (free_slot == 0) {
        uint32_t grown = capacity ? capacity * 2 : 64;
        slots = slots ? mem_realloc2(slots, grown * sizeof(Slot), 0) : mem_alloc2(grown * sizeof(Slot), 0);
        for (uint32_t i = capacity; i < grown; i++) slots[i] = (Slot){1, i + 1 < grown ? i + 2 : 0, NULL, 0};
        free_slot = capacity + 1;
        capacity = grown;
    }
    uint32_t taken = free_slot;
    Slot *s = &slots[taken - 1];
    free_slot = s->next;
    *s = (Slot){s->generation, IN_USE, object, 0};
    live++;
    object_set_instance(object, &class_name, (void *)((uint64_t)s->generation << 32 | taken));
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
    Slot *s = find(instance);
    if (!s || main_thread != THREAD_ID()) return;
    *s = (Slot){s->generation + 1 ? s->generation + 1 : 1, free_slot, NULL, 0};
    free_slot = (uint32_t)(uint64_t)instance;
    live--;
}

static void *get_virtual(void *userdata, GDExtensionConstStringNamePtr name, uint32_t hash) {
    (void)userdata;
    (void)hash;
    return *(const StringName *)name == ready_name ? &ready_name : NULL;
}

static void call_virtual(GDExtensionClassInstancePtr instance, GDExtensionConstStringNamePtr name, void *userdata,
                         const GDExtensionConstTypePtr *args, GDExtensionTypePtr ret) {
    (void)name, (void)userdata, (void)args, (void)ret;
    Slot *s = find(instance);
    if (s && main_thread == THREAD_ID()) s->value++;
}

static int64_t invoke(int64_t id, Slot *s, int64_t amount) {
    switch (id) {
    case ANSWER: return 42;
    case READY_COUNT: return s->value;
    case ADD: return amount + 1;
    case GET_VALUE: return s->value;
    case SET_VALUE: return s->value = amount;
    default: return live;
    }
}

static void call(void *userdata, GDExtensionClassInstancePtr instance, const GDExtensionConstVariantPtr *args,
                 GDExtensionInt count, GDExtensionVariantPtr ret, GDExtensionCallError *error) {
    int64_t id = (int64_t)userdata, amount = 0, want = TAKES_INT(id);
    Slot *s = find(instance);
    error->error = GDEXTENSION_CALL_ERROR_INVALID_METHOD;
    if (!s || main_thread != THREAD_ID()) return;
    if (count != want) {
        error->error = count < want ? GDEXTENSION_CALL_ERROR_TOO_FEW_ARGUMENTS : GDEXTENSION_CALL_ERROR_TOO_MANY_ARGUMENTS;
        error->expected = (int32_t)want;
        return;
    }
    if (want) {
        if (variant_get_type(args[0]) != GDEXTENSION_VARIANT_TYPE_INT) {
            *error = (GDExtensionCallError){GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT, 0, GDEXTENSION_VARIANT_TYPE_INT};
            return;
        }
        variant_to_int(&amount, (GDExtensionVariantPtr)args[0]);
    }
    int64_t result = invoke(id, s, amount);
    if (id != SET_VALUE) int_to_variant(ret, &result);
    error->error = GDEXTENSION_CALL_OK;
}

static void ptrcall(void *userdata, GDExtensionClassInstancePtr instance, const GDExtensionConstTypePtr *args,
                    GDExtensionTypePtr ret) {
    int64_t id = (int64_t)userdata;
    Slot *s = find(instance);
    bool ok = s && main_thread == THREAD_ID();
    int64_t result = ok ? invoke(id, s, TAKES_INT(id) ? *(const int64_t *)args[0] : 0) : 0;
    if (id != SET_VALUE) *(int64_t *)ret = result;
}

static void name(StringName *out, const char *text) { string_name_new_with_latin1_chars(out, text, 0); }

static void initialize(void *userdata, GDExtensionInitializationLevel level) {
    (void)userdata;
    if (level != GDEXTENSION_INITIALIZATION_SCENE) return;
    name(&class_name, "TendonProbe");
    name(&parent_name, "Node");
    name(&ready_name, "_ready");
    name(&empty_name, "");
    name(&amount_name, "amount");
    name(&object_name, "Object");
    name(&notification_name, "notification");
    name(&value_name, "value");
    notification_bind = classdb_get_method_bind(&object_name, &notification_name, 4023243586);

    GDExtensionClassCreationInfo6 info = {0};
    info.is_exposed = 1;
    info.create_instance_func = create;
    info.free_instance_func = release;
    info.get_virtual_call_data_func = get_virtual;
    info.call_virtual_with_data_func = call_virtual;
    classdb_register_extension_class6(library, &class_name, &parent_name, &info);

    uint64_t hint;
    string_new_with_utf8_chars(&hint, "");
    GDExtensionPropertyInfo result = {GDEXTENSION_VARIANT_TYPE_INT, &empty_name, &empty_name, 0, &hint, 6};
    GDExtensionPropertyInfo argument = result;
    argument.name = &amount_name;
    GDExtensionClassMethodArgumentMetadata meta = GDEXTENSION_METHOD_ARGUMENT_METADATA_INT_IS_INT64;
    for (int64_t id = 0; id < METHODS; id++) {
        if (!*METHOD_NAMES[id]) continue;
        name(&method_names[id], METHOD_NAMES[id]);
        GDExtensionClassMethodInfo m = {0};
        m.name = &method_names[id];
        m.method_userdata = (void *)id;
        m.call_func = call;
        m.ptrcall_func = ptrcall;
        m.method_flags = GDEXTENSION_METHOD_FLAGS_DEFAULT;
        m.has_return_value = id != SET_VALUE;
        m.return_value_info = &result;
        m.return_value_metadata = meta;
        m.argument_count = TAKES_INT(id);
        m.arguments_info = &argument;
        m.arguments_metadata = &meta;
        classdb_register_extension_class_method(library, &class_name, &m);
    }
    GDExtensionPropertyInfo value = result;
    value.name = &value_name;
    classdb_register_extension_class_property(library, &class_name, &value, &method_names[SET_VALUE], &method_names[GET_VALUE]);
    variant_get_ptr_destructor(GDEXTENSION_VARIANT_TYPE_STRING)(&hint);
}

static void deinitialize(void *userdata, GDExtensionInitializationLevel level) {
    (void)userdata;
    if (level != GDEXTENSION_INITIALIZATION_SCENE) return;
    classdb_unregister_extension_class(library, &class_name);
    GDExtensionPtrDestructor destroy = variant_get_ptr_destructor(GDEXTENSION_VARIANT_TYPE_STRING_NAME);
    StringName *all[] = {&class_name, &parent_name, &ready_name, &empty_name, &amount_name, &object_name, &notification_name, &value_name};
    for (size_t i = 0; i < sizeof(all) / sizeof(*all); i++) destroy(all[i]);
    for (int i = 0; i < METHODS; i++)
        if (method_names[i]) destroy(&method_names[i]);
    if (slots) mem_free2(slots, 0);
}

EXPORT GDExtensionBool tendon_entry(GDExtensionInterfaceGetProcAddress get_proc_address, GDExtensionClassLibraryPtr p_library,
                                    GDExtensionInitialization *r_initialization) {
#define LOAD(type, name) \
    if (!(name = (GDExtensionInterface##type)get_proc_address(#name))) return 0;
    FUNCTIONS(LOAD)
    library = p_library;
    main_thread = THREAD_ID();
    int_to_variant = get_variant_from_type_constructor(GDEXTENSION_VARIANT_TYPE_INT);
    variant_to_int = get_variant_to_type_constructor(GDEXTENSION_VARIANT_TYPE_INT);
    *r_initialization = (GDExtensionInitialization){GDEXTENSION_INITIALIZATION_SCENE, NULL, initialize, deinitialize};
    return 1;
}
