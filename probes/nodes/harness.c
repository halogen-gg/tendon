/* Starts and stops the callbacks `tendon nodes` writes, in orders Godot never would.
 * Everything that stands in for the engine comes from the other harness. Usage: harness LIBRARY */
#define main other_main
#include "../node/harness.c"
#undef main

static int classes, properties, signals;
static void add_class(GDExtensionClassLibraryPtr l, GDExtensionConstStringNamePtr n, GDExtensionConstStringNamePtr p,
                      const GDExtensionClassCreationInfo6 *info) { (void)l, (void)n, (void)p, (void)info; classes++; }
static void remove_class(GDExtensionClassLibraryPtr l, GDExtensionConstStringNamePtr n) { (void)l, (void)n; classes--; }
static void add_method(GDExtensionClassLibraryPtr l, GDExtensionConstStringNamePtr c, const GDExtensionClassMethodInfo *m) {
    (void)l, (void)c, (void)m;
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

static GDExtensionInterfaceFunctionPtr find(const char *name) {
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
    check(classes == 14 && properties == 19 && signals == 3 && errors == 0, "classes, properties and signals registered");
    init.initialize(init.userdata, GDEXTENSION_INITIALIZATION_SCENE);
    check(classes == 14, "registering twice does nothing");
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
    printf("done: %d checks, %d failures\n", checks, failures);
    return failures != 0;
}
