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

// whisper_ggml fija su propio NDK (29.x): que compile con el de la app, como todo
// lo demás (no hay que instalar otro NDK ni aceptar otra licencia).
subprojects {
    if (name == "whisper_ggml") {
        val useAppNdk: Project.() -> Unit = {
            val app = rootProject.project(":app")
                .extensions.getByType(com.android.build.api.dsl.ApplicationExtension::class.java)
            extensions.getByType(com.android.build.api.dsl.LibraryExtension::class.java)
                .ndkVersion = app.ndkVersion
        }
        if (state.executed) useAppNdk() else afterEvaluate { useAppNdk() }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
