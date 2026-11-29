#![cfg(unix)]

#[path = "../build_support/ort_runtime.rs"]
mod ort_runtime;

use std::os::unix::fs::PermissionsExt;
use std::{env, fs, process::Command};

#[test]
fn default_download_rejects_corrupt_npm_archive() {
    if env::var_os("SPUR_TEST_ORT_BUNDLE_CHILD").is_some() {
        assert_eq!(
            ort_runtime::bundle().unwrap_err().to_string(),
            "downloaded ORT archive SHA-256 mismatch"
        );
        return;
    }

    let out = env::temp_dir().join(format!("spur-ort-bundle-{}", uuid::Uuid::new_v4()));
    fs::create_dir(&out).unwrap();
    let curl = out.join("curl");
    fs::write(
        &curl,
        r#"#!/bin/sh
for arg do
    if [ "${previous-}" = --output ]; then output=$arg; fi
    previous=$arg
done
[ "$previous" = https://registry.npmjs.org/onnxruntime-node/-/onnxruntime-node-1.22.0.tgz ] || exit 22
printf 'corrupt archive\n' > "$output"
"#,
    )
    .unwrap();
    fs::set_permissions(&curl, fs::Permissions::from_mode(0o755)).unwrap();

    let child = Command::new(env::current_exe().unwrap())
        .args(["--exact", "default_download_rejects_corrupt_npm_archive"])
        .env("SPUR_TEST_ORT_BUNDLE_CHILD", "1")
        .env("CARGO_CFG_TARGET_ARCH", "aarch64")
        .env("OUT_DIR", &out)
        .env("PATH", &out)
        .env_remove("SPUR_ORT_ARCHIVE")
        .output();
    fs::remove_dir_all(out).unwrap();
    let child = child.unwrap();
    assert!(
        child.status.success(),
        "{}{}",
        String::from_utf8_lossy(&child.stdout),
        String::from_utf8_lossy(&child.stderr)
    );
}
