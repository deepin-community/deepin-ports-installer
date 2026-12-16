use std::path::Path;

use shared::catalog::{Artifact, Role};

use super::Step;
use crate::Error;
use crate::driver::require_artifact;

const PARTITIONS_MTD: &str = r#"{
  "version": "1.0",
  "format": "mtd",
  "partitions": [
    {
      "name": "bootinfo",
      "offset": "0",
      "size": "128K",
      "image": "factory/bootinfo_spinor.bin"
    },
    {
      "name": "fsbl",
      "offset": "128K",
      "size": "256K",
      "image": "factory/FSBL.bin"
    },
    {
      "name": "env",
      "offset": "384K",
      "size": "64K",
      "image": "env.bin"
    },
    {
      "name": "opensbi",
      "offset": "448K",
      "size": "192K",
      "image": "fw_dynamic.itb"
    },
    {
      "name": "uboot",
      "offset": "640K",
      "size": "-",
      "image": "u-boot.itb"
    }
  ]
}
"#;

const PARTITIONS_GPT_SPLIT: &str = r#"{
    "version": "1.0",
    "format": "gpt",
    "partitions": [
        {
            "name": "bootfs",
            "offset": "4M",
            "size": "256M",
            "image": "bootfs.img",
            "compress": "gzip-5"
        },
        {
            "name": "rootfs",
            "offset": "260M",
            "size": "-",
            "image": "rootfs.ext4",
            "compress": "gzip-5"
        }
    ]
}
"#;

const PARTITIONS_GPT_COMBINED: &str = r#"{
    "version": "1.0",
    "format": "gpt",
    "partitions": [
        {
            "name": "bootinfo",
            "hidden": true,
            "offset": "0K",
            "size": "512",
            "image": "factory/bootinfo_sd.bin",
            "holes": "{\"(80;512)\"}"
        },
        {
            "name": "fsbl",
            "offset": "128K",
            "size": "256K",
            "image": "factory/FSBL.bin"
        },
        {
            "name": "env",
            "offset": "384K",
            "size": "64K",
            "image": "env.bin"
        },
        {
            "name": "opensbi",
            "size": "384K",
            "image": "fw_dynamic.itb"
        },
        {
            "name": "uboot",
            "size": "2M",
            "image": "u-boot.itb"
        },
        {
            "name": "bootfs",
            "offset": "4M",
            "size": "256M",
            "image": "bootfs.img",
            "compress": "gzip-5"
        },
        {
            "name": "rootfs",
            "offset": "260M",
            "size": "-",
            "image": "rootfs.ext4",
            "compress": "gzip-5"
        }
    ]
}
"#;

fn is_spi_bootinfo(path: &Path) -> bool {
    path.file_name()
        .and_then(|name| name.to_str())
        .is_some_and(|name| name.to_ascii_lowercase().contains("spi"))
}

pub(super) fn steps(artifacts: &[Artifact]) -> Result<Vec<Step>, Error> {
    let bootinfo = require_artifact(artifacts, Role::Bootinfo)?;

    let mut steps = vec![
        Step::stage(artifacts, Role::Fsbl)?,
        Step::stage(artifacts, Role::Uboot)?,
    ];

    if is_spi_bootinfo(&bootinfo.path) {
        steps.push(Step::FlashBytes {
            partition: "mtd",
            data: PARTITIONS_MTD.as_bytes(),
        });
        steps.push(Step::FlashBytes {
            partition: "gpt",
            data: PARTITIONS_GPT_SPLIT.as_bytes(),
        });
    } else {
        steps.push(Step::FlashBytes {
            partition: "gpt",
            data: PARTITIONS_GPT_COMBINED.as_bytes(),
        });
    }

    steps.extend([
        Step::flash(artifacts, "bootinfo", Role::Bootinfo)?,
        Step::flash(artifacts, "fsbl", Role::Fsbl)?,
        Step::flash(artifacts, "env", Role::Env)?,
        Step::flash(artifacts, "opensbi", Role::Opensbi)?,
        Step::flash(artifacts, "uboot", Role::Uboot)?,
        Step::flash(artifacts, "bootfs", Role::Boot)?,
        Step::flash(artifacts, "rootfs", Role::Root)?,
    ]);

    Ok(steps)
}

#[cfg(test)]
mod tests {
    use std::path::PathBuf;

    use super::*;

    fn sample_artifacts(bootinfo_name: &str) -> Vec<Artifact> {
        [
            (Role::Bootinfo, bootinfo_name),
            (Role::Fsbl, "FSBL.bin"),
            (Role::Env, "env.bin"),
            (Role::Opensbi, "fw_dynamic.itb"),
            (Role::Uboot, "u-boot.itb"),
            (Role::Boot, "boot.ext4"),
            (Role::Root, "root.ext4"),
        ]
        .into_iter()
        .map(|(role, name)| Artifact {
            path: PathBuf::from(format!("/tmp/{name}")),
            role,
            size: 1024,
        })
        .collect()
    }

    #[test]
    fn selects_mtd_and_split_gpt_for_spi_bootinfo() {
        let steps = steps(&sample_artifacts("bootinfo_spinor.bin")).unwrap();
        assert!(matches!(
            &steps[2],
            Step::FlashBytes {
                partition: "mtd",
                ..
            }
        ));
        assert!(matches!(
            &steps[3],
            Step::FlashBytes { partition: "gpt", data } if *data == PARTITIONS_GPT_SPLIT.as_bytes()
        ));
        assert_eq!(steps.len(), 11);
    }

    #[test]
    fn selects_combined_gpt_for_sd_bootinfo() {
        let steps = steps(&sample_artifacts("bootinfo_sd.bin")).unwrap();
        assert!(matches!(
            &steps[2],
            Step::FlashBytes { partition: "gpt", data } if *data == PARTITIONS_GPT_COMBINED.as_bytes()
        ));
        assert_eq!(steps.len(), 10);
    }
}
