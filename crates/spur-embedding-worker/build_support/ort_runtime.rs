use sha2::{Digest, Sha256};
use std::{
    env, fs, io,
    path::{Path, PathBuf},
    process::Command,
};

const NPM_ARCHIVE: &str = "onnxruntime-node-1.22.0.tgz";
const NPM_ARCHIVE_SHA256: &str = "8007ce525b5b185b77d2b4103d3ec147ecef6d861eb14726d0bdda5e2947dbd7";

struct MacosRuntime {
    release_arch: &'static str,
    release_archive_sha256: &'static str,
    release_dylib_sha256: &'static str,
    npm_arch: &'static str,
    npm_dylib_sha256: &'static str,
}

fn digest(bytes: &[u8]) -> String {
    format!("{:x}", Sha256::digest(bytes))
}

fn archive_digest(path: &Path) -> io::Result<String> {
    let mut digest = Sha256::new();
    io::copy(&mut fs::File::open(path)?, &mut digest)?;
    Ok(format!("{:x}", digest.finalize()))
}

fn verify_archive(path: &Path, expected: &str) -> Result<(), Box<dyn std::error::Error>> {
    if archive_digest(path)? != expected {
        return Err(format!("ORT archive SHA-256 mismatch: {}", path.display()).into());
    }
    Ok(())
}

fn npm_archive(out: &Path) -> Result<PathBuf, Box<dyn std::error::Error>> {
    let archive = out.join(NPM_ARCHIVE);
    if archive.exists() {
        verify_archive(&archive, NPM_ARCHIVE_SHA256)?;
        return Ok(archive);
    }

    let url = format!("https://registry.npmjs.org/onnxruntime-node/-/{NPM_ARCHIVE}");
    let temporary = out.join(format!("{NPM_ARCHIVE}.download"));
    let status = Command::new("curl")
        .args([
            "--fail",
            "--location",
            "--silent",
            "--show-error",
            "--output",
        ])
        .arg(&temporary)
        .arg(&url)
        .status()?;
    if !status.success() {
        return Err(format!("ORT archive download failed: {url} ({status})").into());
    }
    if archive_digest(&temporary)? != NPM_ARCHIVE_SHA256 {
        return Err("downloaded ORT archive SHA-256 mismatch".into());
    }
    fs::rename(&temporary, &archive)?;
    Ok(archive)
}

pub fn bundle() -> Result<(), Box<dyn std::error::Error>> {
    let arch = env::var("CARGO_CFG_TARGET_ARCH")?;
    let runtime = match arch.as_str() {
        "aarch64" => MacosRuntime {
            release_arch: "arm64",
            release_archive_sha256:
                "cab6dcbd77e7ec775390e7b73a8939d45fec3379b017c7cb74f5b204c1a1cc07",
            release_dylib_sha256:
                "2b885992d3d6fa4130d39ec84a80d7504ff52750027c547bb22c86165f19406a",
            npm_arch: "arm64",
            npm_dylib_sha256: "10b8fdb6c3541cf2c2d170264e0501f284658719e1441e0922c34e6e9b45cf7c",
        },
        "x86_64" => MacosRuntime {
            release_arch: "x86_64",
            release_archive_sha256:
                "e4ec94a7696de74fb1b12846569aa94e499958af6ffa186022cfde16c9d617f0",
            release_dylib_sha256:
                "283e595e61cf65df7a6b1d59a1616cbd35c8b6399dd90d799d99b71a3ff83160",
            npm_arch: "x64",
            npm_dylib_sha256: "2e4bb2d31348265a9f416587972363a60851f577c3600f22cf92e00030c487fc",
        },
        _ => return Err(format!("unsupported macOS ORT architecture: {arch}").into()),
    };
    let out = PathBuf::from(env::var_os("OUT_DIR").ok_or("missing OUT_DIR")?);
    let (archive, member, dylib_hash) = if let Some(path) = env::var_os("SPUR_ORT_ARCHIVE") {
        let archive = PathBuf::from(path);
        verify_archive(&archive, runtime.release_archive_sha256)?;
        (
            archive,
            format!(
                "onnxruntime-osx-{}-1.22.0/lib/libonnxruntime.1.22.0.dylib",
                runtime.release_arch
            ),
            runtime.release_dylib_sha256,
        )
    } else {
        (
            npm_archive(&out)?,
            format!(
                "package/bin/napi-v6/darwin/{}/libonnxruntime.1.22.0.dylib",
                runtime.npm_arch
            ),
            runtime.npm_dylib_sha256,
        )
    };
    let extracted = Command::new("tar")
        .arg("-xOf")
        .arg(&archive)
        .arg(&member)
        .output()?;
    if !extracted.status.success() {
        return Err(format!(
            "extract ORT dylib: {}",
            String::from_utf8_lossy(&extracted.stderr)
        )
        .into());
    }
    if digest(&extracted.stdout) != dylib_hash {
        return Err("ORT dylib SHA-256 mismatch".into());
    }
    let library = out.join("libonnxruntime.1.22.0.dylib");
    fs::write(&library, &extracted.stdout)?;
    println!(
        "cargo:rustc-env=SPUR_BUNDLED_ORT_PATH={}",
        Path::new(&library).display()
    );
    println!("cargo:rustc-env=SPUR_BUNDLED_ORT_SHA256={dylib_hash}");
    Ok(())
}
