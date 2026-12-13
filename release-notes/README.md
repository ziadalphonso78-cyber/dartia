# Release notes

One file per version, named after the version in `pubspec.yaml` without the
build number: `0.4.0.md` for `version: 0.4.0+5`.

The publish step in `.github/workflows/build-aab.yml` reads
`release-notes/<version>.md` and puts it in the release body, under a first line
naming the version and above the signing certificate. Nothing about a version is
written into the workflow itself, so a release cannot come out describing an
older one. A version with no file here still publishes: the release then says
the write-up is missing instead of showing someone else's feature list.

Write what changed for a person using the app, not a commit list.
