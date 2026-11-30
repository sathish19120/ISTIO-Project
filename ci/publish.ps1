$ErrorActionPreference = 'Stop'

@'
import json
import os
import pathlib
import re
import subprocess
import tempfile

reports = pathlib.Path("reports")
image = json.loads(
    (reports / "image.json").read_text(encoding="utf-8-sig")
)

tag = image.get("tag")
revision = image.get("revision")
if not isinstance(tag, str) or not tag or not revision:
    raise SystemExit("reports/image.json is missing tag or revision.")

token = pathlib.Path(os.environ["PAT_FILE"]).read_text(
    encoding="utf-8-sig"
).strip()

if not re.fullmatch(r"dckr_pat_[A-Za-z0-9_-]+", token):
    raise SystemExit("Invalid Docker Hub PAT file.")

with tempfile.TemporaryDirectory(prefix="meshshop-auth-") as auth:
    docker = ["docker", "--config", auth]

    subprocess.run(
        docker + [
            "login", "docker.io",
            "--username", "sathishsiddamsetty",
            "--password-stdin",
        ],
        input=token.encode("ascii"),
        check=True,
    )

    subprocess.run(docker + ["push", tag], check=True)
    subprocess.run(docker + ["pull", tag], check=True)

    inspected = json.loads(subprocess.check_output(
        docker + ["image", "inspect", tag]
    ))

    repo = os.environ["IMAGE_REPO"].removeprefix("docker.io/")
    pattern = re.compile(
        r"(?:docker\.io/)?" + re.escape(repo) + r"@sha256:[a-f0-9]{64}"
    )

    digest = next(
        (
            entry
            for entry in inspected[0].get("RepoDigests", [])
            if pattern.fullmatch(entry)
        ),
        None,
    )

    if not digest:
        raise SystemExit("No matching registry digest was found.")

    (reports / "release-image.json").write_text(
        json.dumps({
            "image": digest,
            "revision": revision,
            "tag": tag,
        }, indent=2),
        encoding="utf-8",
    )

    print("Published verified image:", digest)
'@ | python -

if ($LASTEXITCODE -ne 0) {
    throw 'Image publishing failed. See the error above.'
}
