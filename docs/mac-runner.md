# Running the Mac jobs on your own Mac

GitHub often has no Apple silicon machine free, so the jobs that build and test the app can wait for hours. [`scripts/mac-runner.sh`](../scripts/mac-runner.sh) runs them on a Mac you own instead. Every 30 seconds it looks for a waiting job, and runs each one in a new [Tart](https://github.com/openai/tart) virtual machine that it deletes afterward. The machine never gets your GitHub login. Signing always stays on GitHub's machines, so the signing key never comes here. Builds of the latest `main` stay there too, because this Mac runs one job at a time and they would hold up pull requests and releases.

Only use it while pull requests are limited to collaborators (Settings → General → Features → Pull requests), because a pull request can change what a job runs. The script refuses jobs otherwise.

## Set it up

It needs about 150 GB of free disk space, and uses 12 GB of memory while a job runs.

1. Install Tart and log in to the [GitHub CLI](https://cli.github.com): `brew install openai/tools/tart gh && gh auth login`
2. Let Softnet, which comes with Tart, block jobs from reaching this Mac and your local network. It needs to run as root. Repeat this whenever Homebrew updates Softnet, or jobs will wait:

   ```sh
   softnet=$(readlink -f "$(which softnet)")
   sudo chown root "$softnet" && sudo chmod u+s "$softnet"
   ```

3. Download macOS and Xcode, and add Rust and the GitHub Actions runner: `scripts/mac-runner.sh prepare`
4. Start it now and at every login: `scripts/mac-runner.sh install`. Run this again after changing the script.
5. Send the jobs to it: `gh variable set MAC_RUNNER --body sift-mac -R srtfisher/sift`

It writes to `~/Library/Logs/sift-runner.log`. While the Mac is asleep or off, jobs wait for it.

## Turn it off

`gh variable delete MAC_RUNNER -R srtfisher/sift` sends new jobs back to GitHub's machines. Cancel any that are already waiting for this Mac and push again.

To remove everything from the Mac, also run `scripts/mac-runner.sh uninstall`, then `brew uninstall tart softnet`.

## Update the GitHub Actions runner

When GitHub releases a new version, every job downloads it before starting, and the log says so. To stop that, run `tart delete sift-runner` and `scripts/mac-runner.sh prepare`.

## Update Xcode

Change `image` in the script to a newer [tag](https://github.com/cirruslabs/macos-image-templates/pkgs/container/macos-tahoe-xcode), then run `tart delete sift-runner` and `scripts/mac-runner.sh prepare`, and install the script again.
