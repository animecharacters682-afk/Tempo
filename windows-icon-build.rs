fn main() {
    println!("cargo:rerun-if-changed=assets/tempo.ico");

    if std::env::var("CARGO_CFG_TARGET_OS").as_deref() == Ok("windows") {
        let version = env!("CARGO_PKG_VERSION");
        let file_version = format!("{version}.0");
        let mut resource = winres::WindowsResource::new();
        resource
            .set_icon("assets/tempo.ico")
            .set_language(0x0409)
            .set("CompanyName", "ZyroRBX")
            .set("FileDescription", "Tempo desktop macro workspace")
            .set("FileVersion", &file_version)
            .set("InternalName", "Tempo")
            .set("OriginalFilename", "Tempo.exe")
            .set("ProductName", "Tempo")
            .set("ProductVersion", version)
            .set("LegalCopyright", "Copyright (c) ZyroRBX");

        resource.compile().expect("Failed to embed Tempo's Windows icon and version resources");
    }
}
