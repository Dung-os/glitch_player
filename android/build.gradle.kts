import org.gradle.api.tasks.compile.JavaCompile
import org.jetbrains.kotlin.gradle.dsl.JvmTarget
import org.jetbrains.kotlin.gradle.tasks.KotlinCompile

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

// on_audio_query_android 1.1.0 predates AGP 8+:
// - it has no `namespace` in its Android extension;
// - it hardcodes compileSdkVersion 33;
// - its Kotlin task falls back to the JDK version while Java stays on 11.
//
// The configuration below runs for that single plugin project only. The
// afterEvaluate action is registered before the plugin project is evaluated,
// so it executes before AGP finalizes the DSL and creates variants.
subprojects {
    if (name == "on_audio_query_android") {
        plugins.withId("com.android.library") {
            extensions.findByName("android")?.let { androidExtension ->
                androidExtension.javaClass
                    .getMethod("setNamespace", String::class.java)
                    .invoke(androidExtension, "com.lucasjosino.on_audio_query")
            }
        }

        afterEvaluate {
            val androidExtension = extensions.findByName("android")
            if (androidExtension != null) {
                // Keep the third-party module in lockstep with :app. This
                // prevents Gradle from resolving and downloading SDK 33.
                val appCompileSdk = runCatching {
                    val appAndroid = rootProject
                        .project(":app")
                        .extensions
                        .findByName("android")
                    appAndroid?.javaClass
                        ?.getMethod("getCompileSdk")
                        ?.invoke(appAndroid) as? Int
                }.getOrNull() ?: 37

                try {
                    androidExtension.javaClass
                        .getMethod("setCompileSdk", Int::class.javaObjectType)
                        .invoke(androidExtension, appCompileSdk)
                } catch (error: Exception) {
                    throw GradleException(
                        "Could not set compileSdk=$appCompileSdk for " +
                            "on_audio_query_android.",
                        error,
                    )
                }

                // Older AGP DSLs can also keep a `compileSdkVersion` mirror.
                // Set it when available, but treat `compileSdk` as canonical.
                runCatching {
                    androidExtension.javaClass
                        .getMethod("setCompileSdkVersion", Int::class.javaPrimitiveType!!)
                        .invoke(androidExtension, appCompileSdk)
                }

                logger.lifecycle(
                    "on_audio_query_android: namespace and compileSdk " +
                        "($appCompileSdk) aligned with :app.",
                )
            }
        }

        // Use the modern Kotlin compiler DSL. `kotlinOptions {}` is removed /
        // deprecated in Kotlin 2.4 and fails under Gradle 9.
        tasks.withType<KotlinCompile>().configureEach {
            compilerOptions {
                jvmTarget.set(JvmTarget.JVM_11)
            }
        }

        // Java tasks for this module report target 11. Pin them explicitly so
        // Java and Kotlin cannot drift apart again.
        tasks.withType<JavaCompile>().configureEach {
            sourceCompatibility = JavaVersion.VERSION_11.toString()
            targetCompatibility = JavaVersion.VERSION_11.toString()
        }
    }
}

subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
