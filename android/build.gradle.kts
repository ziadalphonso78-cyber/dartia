allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}

// Plugins published before Android API 36 pin their own module's compileSdk
// (file_picker 8.3.7 uses 34). Flutter 3.50's flutter_plugin_android_lifecycle
// publishes AAR metadata that requires consumers to compile against 36, so the
// build fails in :file_picker:checkReleaseAarMetadata. Raise every Android
// module to the same compileSdk the app uses; targetSdk and minSdk are
// untouched. Reflection keeps this working across AGP DSL type names.
subprojects {
    afterEvaluate {
        val androidExtension = extensions.findByName("android") ?: return@afterEvaluate
        androidExtension.javaClass.methods
            .firstOrNull { it.name == "setCompileSdk" && it.parameterTypes.size == 1 }
            ?.invoke(androidExtension, 36)
    }
}
