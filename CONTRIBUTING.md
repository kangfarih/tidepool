# Contributing

Issues and pull requests are welcome.

## Reporting a problem

Open an issue with your macOS version, what you did and what happened. For a crash, attach the report from `~/Library/Logs/DiagnosticReports`. Reports and `removals.log` can contain file paths and names, so remove anything private first.

## Sending a change

1. Keep each pull request to one thing.
2. Check that `swift build -c release` passes without warnings.
3. Run the app and try what you changed. See [development notes](docs/development.md).

## Changes that remove files

Tidepool only deletes from a fixed list. For a new cleanup item, say which tool owns the folder and link to its documentation showing that it is rebuilt or downloaded again. Do not copy code or rules from projects whose licenses are not compatible with GPL-3.0, and credit where an adapted rule came from. Contributions are licensed under GPL-3.0.
