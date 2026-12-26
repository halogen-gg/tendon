/* Starts and stops the callbacks `tendon nodes` writes, in orders Godot never would.
 * Everything that stands in for the engine comes from the other harness. Usage: harness LIBRARY */
#define main other_main
#include "../node/harness.c"
#undef main

static int classes, properties, signals;
static GDExtensionClassCreationInfo6 subject;
static GDExtensionClassMethodInfo label_index, set_health;
static void add_class(GDExtensionClassLibraryPtr l, GDExtensionConstStringNamePtr n, GDExtensionConstStringNamePtr p,
                      const GDExtensionClassCreationInfo6 *info) {
    (void)l, (void)p;
    if (!strcmp(text_of(n), "TendonSubject")) subject = *info;
    classes++;
}
static void remove_class(GDExtensionClassLibraryPtr l, GDExtensionConstStringNamePtr n) { (void)l, (void)n; classes--; }
static void add_method(GDExtensionClassLibraryPtr l, GDExtensionConstStringNamePtr c, const GDExtensionClassMethodInfo *m) {
    (void)l;
    if (strcmp(text_of(c), "TendonSubject")) return;
    if (!strcmp(text_of(m->name), "label_index")) label_index = *m;
    if (!strcmp(text_of(m->name), "set_health")) set_health = *m;
}
static void add_property(GDExtensionClassLibraryPtr l, GDExtensionConstStringNamePtr c, const GDExtensionPropertyInfo *info,
                         GDExtensionConstStringNamePtr s, GDExtensionConstStringNamePtr g) {
    (void)l, (void)c, (void)info, (void)s, (void)g;
    properties++;
}
static void add_signal(GDExtensionClassLibraryPtr l, GDExtensionConstStringNamePtr c, GDExtensionConstStringNamePtr s,
                       const GDExtensionPropertyInfo *info, GDExtensionInt n) {
    (void)l, (void)c, (void)s, (void)info, (void)n;
    signals++;
}

/* A method looked up in one life of the extension is no good in the next: Godot may have freed it. */
static uintptr_t life = 1;
static int lookups, stale;
static GDExtensionMethodBindPtr look_up(GDExtensionConstStringNamePtr c, GDExtensionConstStringNamePtr m, GDExtensionInt h) {
    (void)c, (void)h;
    lookups++;
    return (GDExtensionMethodBindPtr)(life * 16 + (!strcmp(text_of(m), "is_class") ? 1 : !strcmp(text_of(m), "get_index") ? 2 : 3));
}
static void engine_call(GDExtensionMethodBindPtr bind, GDExtensionObjectPtr o, const GDExtensionConstTypePtr *args, GDExtensionTypePtr ret) {
    uintptr_t b = (uintptr_t)bind;
    (void)o;
    stale += b / 16 != life;
    if (b % 16 == 1) *(uint8_t *)ret = !strcmp(text_of(args[0]), "Label");
    if (b % 16 == 2) *(int64_t *)ret = 7;
}
static GDObjectInstanceID id_of(GDExtensionConstObjectPtr o) { return (GDObjectInstanceID)(uintptr_t)o; }
static GDExtensionObjectPtr by_id(GDObjectInstanceID id) { return (GDExtensionObjectPtr)(uintptr_t)id; }

/* What the running extension asks Godot's allocator for. Blood's own memory doesn't go through it. */
static void count_memory(GDExtensionClassInstancePtr on, GDExtensionConstTypePtr *args) {
    int64_t ret = 0, value = 5;
    GDExtensionConstTypePtr values[] = {&value};
    int before = allocations, held = blocks;
    for (int i = 0; i < 1000; i++) {
        label_index.ptrcall_func(label_index.method_userdata, on, args, &ret);
        set_health.ptrcall_func(set_health.method_userdata, on, values, NULL);
    }
    check(allocations == before, "2000 calls ask for no memory");
    for (int i = 0; i < 10000; i++) {
        subject.create_instance_func(subject.class_userdata, 0);
        subject.free_instance_func(subject.class_userdata, last_instance);
    }
    check(allocations == before + 1 && blocks == held + 1, "10000 nodes made and freed one by one use the same block");
    enum { MANY = 100000 };
    static GDExtensionClassInstancePtr many[MANY];
    int kept[2];
    for (int round = 0; round < 2; round++) {
        for (int i = 0; i < MANY; i++) {
            subject.create_instance_func(subject.class_userdata, 0);
            many[i] = last_instance;
        }
        for (int i = 0; i < MANY; i++) subject.free_instance_func(subject.class_userdata, many[i]);
        kept[round] = blocks - held;
    }
    /* 4 MiB of them, and a few blocks for the table of nodes. */
    check(kept[0] > 5000 && kept[0] < MANY / 2 && kept[1] == kept[0], "of 100000 nodes at once, a class keeps only some blocks for later");
    printf("     %d blocks kept\n", kept[0]);
}

/* One life in which a method casts a node and calls it, twice. */
static bool live_and_die(GDExtensionInitializationFunction entry, GDExtensionInterfaceGetProcAddress proc, int token) {
    GDExtensionInitialization init = {0};
    life++, lookups = 0;
    if (!entry(proc, &token, &init)) return false;
    for (int i = 0; i <= 3; i++) init.initialize(init.userdata, (GDExtensionInitializationLevel)i);
    subject.create_instance_func(subject.class_userdata, 0);
    GDExtensionClassInstancePtr on = last_instance;
    void *node = (void *)(uintptr_t)0x5000;
    GDExtensionConstTypePtr args[] = {&node};
    int64_t first = 0, second = 0;
    int before = lookups;
    label_index.ptrcall_func(label_index.method_userdata, on, args, &first);
    int fresh = lookups - before;
    label_index.ptrcall_func(label_index.method_userdata, on, args, &second);
    bool kept = lookups == before + fresh;
    if (life == 2) count_memory(on, args);
    subject.free_instance_func(subject.class_userdata, on);
    for (int i = 3; i >= 0; i--) init.deinitialize(init.userdata, (GDExtensionInitializationLevel)i);
    return first == 7 && second == 7 && fresh == 2 && kept;
}

static GDExtensionInterfaceFunctionPtr find(const char *name) {
    if (!strcmp(name, "classdb_get_method_bind")) return (GDExtensionInterfaceFunctionPtr)look_up;
    if (!strcmp(name, "object_method_bind_ptrcall")) return (GDExtensionInterfaceFunctionPtr)engine_call;
    if (!strcmp(name, "object_get_instance_id")) return (GDExtensionInterfaceFunctionPtr)id_of;
    if (!strcmp(name, "object_get_instance_from_id")) return (GDExtensionInterfaceFunctionPtr)by_id;
    if (!strcmp(name, "classdb_register_extension_class6")) return (GDExtensionInterfaceFunctionPtr)add_class;
    if (!strcmp(name, "classdb_unregister_extension_class")) return (GDExtensionInterfaceFunctionPtr)remove_class;
    if (!strcmp(name, "classdb_register_extension_class_method")) return (GDExtensionInterfaceFunctionPtr)add_method;
    if (!strcmp(name, "classdb_register_extension_class_property")) return (GDExtensionInterfaceFunctionPtr)add_property;
    if (!strcmp(name, "classdb_register_extension_class_signal")) return (GDExtensionInterfaceFunctionPtr)add_signal;
    return get_proc(name);
}

static void levels(GDExtensionInitialization *init, bool up) {
    for (int i = 0; i <= 3; i++) {
        int level = up ? i : 3 - i;
        (up ? init->initialize : init->deinitialize)(init->userdata, (GDExtensionInitializationLevel)level);
    }
}

int main(int argc, char **argv) {
    void *library = argc == 2 ? OPEN(argv[1]) : NULL;
    GDExtensionInitializationFunction entry = library ? (GDExtensionInitializationFunction)FIND(library, "tendon_entry") : NULL;
    check(entry != NULL, "library loads");
    if (!entry) return other_main(0, NULL);
    int token;
    GDExtensionInitialization init = {0};
    check(entry(find, &token, &init) == 1, "entry accepts the engine");
    levels(&init, true);
    check(classes == 58 && properties == 54 && signals == 6 && errors == 0, "classes, properties and signals registered");
    init.initialize(init.userdata, GDEXTENSION_INITIALIZATION_SCENE);
    check(classes == 58, "registering twice does nothing");
    init.deinitialize(init.userdata, GDEXTENSION_INITIALIZATION_SCENE);
    init.deinitialize(init.userdata, GDEXTENSION_INITIALIZATION_SCENE);
    check(classes == 0 && errors == 0, "unregistering twice does nothing");
    levels(&init, false);
    check(blocks == 1 && names == 0, "every block, name and string released");
    levels(&init, false);
    levels(&init, true);
    check(classes == 0 && blocks == 1 && names == 0 && errors == 0, "shutting down twice, or starting after that, does nothing");
    for (int i = 0; i < 1000; i++) {
        if (!entry(find, &token, &init)) break;
        levels(&init, true);
        levels(&init, false);
    }
    check(classes == 0 && blocks == 1001 && names == 0 && errors == 0, "1000 more starts and stops leave nothing else behind");
    check(live_and_die(entry, find, token), "methods and class names are looked up once");
    check(live_and_die(entry, find, token) && stale == 0, "and again after a restart, never kept from before");
    check(classes == 0 && blocks == 1003 && names == 0 && errors == 0, "and those names are released too");
    printf("done: %d checks, %d failures\n", checks, failures);
    return failures != 0;
}
