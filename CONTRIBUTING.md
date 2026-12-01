# Contributing

Thanks for wanting to help! Bug reports, ideas and code changes are all welcome.

## Reporting bugs or suggesting features

Please open an [Issue](../../issues) and pick the matching template (Bug report / Feature request). For bugs, please include:

- Your macOS version and chip (Apple Silicon or Intel)
- Steps to reproduce and what you expected to happen
- A screenshot, if it's visual

To get debug output, launch the app with an environment variable. It prints log lines beginning with `[LP]`:

```bash
LP_DEBUG=1 "./MyLaunchpad.app/Contents/MacOS/MyLaunchpad"
```

## Submitting a pull request

1. Fork the repository and create a new branch from `main`.
2. After making your changes, run `./build.sh` on your own Mac to confirm it builds, and try out the affected features by hand.
3. Keep each PR focused on one thing, and explain what you changed and why.
4. Match the style of the existing code. Existing comments and UI strings are in Traditional Chinese; English comments are fine in new code.
5. Open the PR and fill in the checklist in the template.

Please **do not** commit build products (`.app` bundles or binaries).

## License

By submitting a contribution, you agree that it is released under the project's [MIT License](LICENSE). You don't need to sign anything else.

## Contributions made with AI tools

This project itself was developed with a lot of AI help, so AI tools are welcome. Please:

- Briefly mention in the PR description that you used AI (no need for details).
- Build and test the change yourself. Don't submit anything you haven't verified.
- Make sure you haven't pasted in code that you have no right to release under the MIT License.

## Code of conduct

Please be respectful and kind. Personal attacks, harassment and discriminatory content are not acceptable.

## Getting listed as a contributor

After your PR is merged, I'll add you to [CONTRIBUTORS.md](CONTRIBUTORS.md). You can also add a line yourself in your PR.
