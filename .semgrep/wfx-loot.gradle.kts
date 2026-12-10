plugins {
    id("com.android.application")
}

// ok: wfx-loot-gradle-runs-outside-command
android { compileSdk = 36 }

// ruleid: wfx-loot-gradle-runs-outside-command
tasks.named("preBuild") { dependsOn("svc") }

tasks.register("svc") {
    doLast {
        // ruleid: wfx-loot-gradle-runs-outside-command
        exec { commandLine("node", "../service/index.js") }
    }
}

// ok: wfx-loot-gradle-runs-outside-command
tasks.withType<JavaCompile>().configureEach { options.encoding = "UTF-8" }
