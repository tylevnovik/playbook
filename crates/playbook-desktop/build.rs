use std::{env, fs, path::PathBuf};

fn main() {
    let out = PathBuf::from(env::var_os("OUT_DIR").unwrap());
    println!("cargo:rerun-if-changed=art");
    for name in ["harbor", "lin", "carter", "sean", "logo"] {
        let source = fs::read_to_string(format!("art/{name}.svg")).unwrap();
        let tree = resvg::usvg::Tree::from_str(&source, &Default::default()).unwrap();
        let size = tree.size().to_int_size();
        let mut image = resvg::tiny_skia::Pixmap::new(size.width(), size.height()).unwrap();
        resvg::render(&tree, Default::default(), &mut image.as_mut());
        image.save_png(out.join(format!("{name}.png"))).unwrap();
        if name == "logo" {
            let mut ico = vec![0, 0, 1, 0, 1, 0, 0, 0, 0, 0, 1, 0, 32, 0];
            let bytes = image.encode_png().unwrap();
            ico.extend((bytes.len() as u32).to_le_bytes());
            ico.extend(22u32.to_le_bytes());
            ico.extend(bytes);
            fs::write(out.join("app.ico"), ico).unwrap();
        }
    }
    let version = env!("CARGO_PKG_VERSION");
    let rc = out.join("playbook.rc");
    fs::write(
        &rc,
        format!(
            r#"1 ICON "{}"
1 VERSIONINFO
FILEVERSION {},0
PRODUCTVERSION {},0
FILEOS 0x40004
FILETYPE 1
BEGIN
 BLOCK "StringFileInfo"
 BEGIN
   BLOCK "040904b0"
   BEGIN
     VALUE "FileDescription", "Playbook"
     VALUE "ProductName", "Playbook"
     VALUE "OriginalFilename", "playbook.exe"
     VALUE "ProductVersion", "{version}"
     VALUE "FileVersion", "{version}"
   END
 END
 BLOCK "VarFileInfo"
 BEGIN
   VALUE "Translation", 0x409, 1200
 END
END"#,
            out.join("app.ico").display().to_string().replace('\\', "/"),
            version.replace('.', ","),
            version.replace('.', ",")
        ),
    )
    .unwrap();
    embed_resource::compile(rc, embed_resource::NONE)
        .manifest_required()
        .unwrap();
}
