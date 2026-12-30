plugins {
    java
}

// Bytecode for 21 so the app also builds on older local JDKs; the template builds and runs it
// on 25. (`release` uses the running JDK; a toolchain would need JDK 21 in the build image.)
tasks.withType<JavaCompile> {
    options.release = 21
}

tasks.jar {
    manifest { attributes["Main-Class"] = "example.Main" }
}
