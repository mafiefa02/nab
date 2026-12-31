# Release Nab

`main` is the only long-lived branch. Work happens on a branch and arrives through a pull request. There are two channels, and both come from `main`.

| Channel | When | Version | Who gets it |
| --- | --- | --- | --- |
| Nightly | Every night at about 01:17 WIB, if `main` has new commits | `1.0.1-nightly.20270102.63` | People who chose **Nightly** in Settings |
| Stable | When you start it | `1.0.1` | Everyone |

A stable release is always built from the commit of the latest nightly. Code that no nightly shipped cannot reach everyone. People on Nightly get the stable release too, because its build number is just above that of its nightly.

## Ship a stable release

1. Use the latest nightly for a while.
2. Start the release:

	```
	gh workflow run release.yml -f channel=stable
	```

	It raises the last number of the version. To choose the version yourself, add `-f version=1.1.0`.
3. Wait for the run to finish. Its last job checks that the feed offers the new version.

Installed copies look for a new version once a day. To publish a nightly now, run the same command with `-f channel=nightly`.

## Take back a bad release

1. Delete the release, and keep its tag. The tag says that this version and its build number are used up.

	```
	gh release delete v1.0.1
	```

	If it is a stable release, delete the nightly from the same commit too. Otherwise the next stable release can be built from it.
2. Open the newest run of the Release workflow that published something, and re-run its **feed** job. The feed is built from the releases that exist, so it offers the one before.
3. Merge a fix or a revert. The next nightly ships it. A copy that already updated does not go back to an older version.

## What must stay as it is

- **The `update-feed` release.** Every installed copy reads `appcast.xml` from it. If you delete it, no copy finds updates until the **feed** job runs again.
- **Immutable releases stay off** in the repository settings. With them on, GitHub refuses to replace `appcast.xml`.
- **The signing key.** Installed copies accept only versions signed with it. If it is lost, they can never update again, and everyone has to install Nab by hand. It is in the login keychain of the Mac that made it, under the account `nab`, and in the repository secret `SPARKLE_PRIVATE_KEY`. GitHub never shows a secret again, so keep a third copy in a password manager.
- **The history of `main`.** Sparkle compares build numbers, and the build number comes from the number of commits. A force push that removes commits makes the next version look older. The workflow stops when that happens.
- **The bundle id `com.mafiefa.nab`.** macOS ties the Screen Recording permission to it.

## When something fails

Every job can run again with **Re-run failed jobs**. A release becomes public only when all its files are there, and a public release is never changed.

GitHub turns off the nightly schedule after 60 days without activity in the repository. Turn it on again on the Actions page.

## Signing

Nab has no Apple Developer ID certificate. Updates are safe without one, because Sparkle checks its own signature before it opens a download. The cost is the first launch, when macOS asks the user to confirm in System Settings that they trust Nab. A Developer ID costs 99 US dollars a year and would remove that step. Copies that are already installed could still update to a version signed with it.

## Check a change to updates

Run the [verify-nab-update](../.claude/skills/verify-nab-update/SKILL.md) skill.
