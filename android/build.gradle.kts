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
// module to the compileSdk the app uses; targetSdk and minSdk are untouched.
// Reflection keeps this independent of AGP DSL type names, and the try/catch
// covers modules this build has already evaluated (:app, via
// evaluationDependsOn above), where afterEvaluate may no longer be registered.
subprojects {
    fun dartiaRaiseCompileSdk() {
        val androidExtension = extensions.findByName("android") ?: return
        val setter = androidExtension.javaClass.methods
            .firstOrNull { it.name == "setCompileSdk" && it.parameterTypes.size == 1 }
        if (setter == null) {
            logger.lifecycle("dartia: no compileSdk setter on ${project.path}")
        } else {
            setter.invoke(androidExtension, 36)
            logger.lifecycle("dartia: compileSdk 36 set on ${project.path}")
        }
    }
    try {
        afterEvaluate { dartiaRaiseCompileSdk() }
    } catch (e: IllegalStateException) {
        dartiaRaiseCompileSdk()
    }
}
