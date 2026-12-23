allprojects {
    repositories {
        google()
        mavenCentral()
        maven { url = uri("https://jitpack.io") }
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
    // Fix only the legacy plugin blocking the build.
    if (name != "on_audio_query_android") return@subprojects

    afterEvaluate {
        if (extensions.findByName("android") == null) return@afterEvaluate
        val androidExt = extensions.findByName("android")

        // Namespace missing in on_audio_query_android 1.1.0 (AGP 8+/9 requirement).
        try {
            val getNamespace = androidExt?.javaClass?.getMethod("getNamespace")
            val current = getNamespace?.invoke(androidExt) as? String
            if (current.isNullOrBlank()) {
                val setNamespace = androidExt?.javaClass?.getMethod("setNamespace", String::class.java)
                setNamespace?.invoke(androidExt, "com.lucasjosino.on_audio_query")
            }
        } catch (_: Exception) {
        }

        // compileSdk too low for transitive AndroidX deps required by this build.
        try {
            val methods = androidExt?.javaClass?.methods ?: emptyArray()
            val setCompileSdkVersion = methods.firstOrNull { it.name == "setCompileSdkVersion" && it.parameterCount == 1 }
            if (setCompileSdkVersion != null) {
                val p = setCompileSdkVersion.parameterTypes.first()
                when (p) {
                    Int::class.javaPrimitiveType, Int::class.javaObjectType -> setCompileSdkVersion.invoke(androidExt, 36)
                    String::class.java -> setCompileSdkVersion.invoke(androidExt, "android-36")
                }
            } else {
                val setCompileSdk = methods.firstOrNull { it.name == "setCompileSdk" && it.parameterCount == 1 }
                val p = setCompileSdk?.parameterTypes?.firstOrNull()
                if (p == Int::class.javaPrimitiveType || p == Int::class.javaObjectType) {
                    setCompileSdk?.invoke(androidExt, 36)
                }
            }
        } catch (_: Exception) {
        }

        // Align Java/Kotlin JVM targets (plugin compiles Java as 11; force Kotlin to 11).
        try {
            val compileOptions = androidExt?.javaClass?.getMethod("getCompileOptions")?.invoke(androidExt)
            val javaVersionClass = Class.forName("JavaVersion")
            val v11 = javaVersionClass.getField("VERSION_11").get(null)
            compileOptions?.javaClass?.getMethod("setSourceCompatibility", javaVersionClass)?.invoke(compileOptions, v11)
            compileOptions?.javaClass?.getMethod("setTargetCompatibility", javaVersionClass)?.invoke(compileOptions, v11)
        } catch (_: Exception) {
        }

        // Old kotlinOptions DSL (used by this plugin)
        try {
            val kotlinOptions = androidExt?.javaClass?.getMethod("getKotlinOptions")?.invoke(androidExt)
            kotlinOptions?.javaClass?.getMethod("setJvmTarget", String::class.java)?.invoke(kotlinOptions, "11")
        } catch (_: Exception) {
        }

        // New compilerOptions DSL fallback
        try {
            val kotlinExt = extensions.findByName("kotlin")
            val compilerOptions = kotlinExt?.javaClass?.getMethod("getCompilerOptions")?.invoke(kotlinExt)
            val jvmTargetClass = Class.forName("org.jetbrains.kotlin.gradle.dsl.JvmTarget")
            val jvm11 = jvmTargetClass.getField("JVM_11").get(null)
            val setJvmTarget = compilerOptions?.javaClass?.getMethod("setJvmTarget", jvmTargetClass)
            setJvmTarget?.invoke(compilerOptions, jvm11)
        } catch (_: Exception) {
        }
    }

    tasks.withType(org.jetbrains.kotlin.gradle.tasks.KotlinCompile::class.java).configureEach {
        compilerOptions {
            jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_11)
        }
    }
    tasks.withType(JavaCompile::class.java).configureEach {
        sourceCompatibility = "11"
        targetCompatibility = "11"
    }
}

subprojects {
    // media_store_plus 0.1.3 hardcodes compileSdkVersion 33, but the AndroidX
    // libraries it resolves now require compileSdk 34+. Scope the bump to this
    // one module so no other plugin's SDK level changes.
    if (name != "media_store_plus") return@subprojects

    afterEvaluate {
        val androidExt = extensions.findByName("android") ?: return@afterEvaluate
        try {
            val methods = androidExt.javaClass.methods
            val setCompileSdkVersion = methods.firstOrNull {
                it.name == "setCompileSdkVersion" && it.parameterCount == 1
            }
            if (setCompileSdkVersion != null) {
                when (setCompileSdkVersion.parameterTypes.first()) {
                    Int::class.javaPrimitiveType, Int::class.javaObjectType ->
                        setCompileSdkVersion.invoke(androidExt, 37)
                    String::class.java ->
                        setCompileSdkVersion.invoke(androidExt, "android-37")
                }
            } else {
                val setCompileSdk = methods.firstOrNull {
                    it.name == "setCompileSdk" && it.parameterCount == 1
                }
                val type = setCompileSdk?.parameterTypes?.firstOrNull()
                if (type == Int::class.javaPrimitiveType || type == Int::class.javaObjectType) {
                    setCompileSdk?.invoke(androidExt, 37)
                }
            }
        } catch (_: Exception) {
        }
    }
}

subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
