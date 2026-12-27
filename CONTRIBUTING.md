# Contributing to Riva

Start with the [architecture](docs/architecture.md). Keep a change small enough to test on its own.

1. Reproduce the issue with a synthetic fixture. Strip hostnames, tokens and personal data.
2. For catalog changes, add a case to [Tests/catalog.py](Tests/catalog.py) and exercise it without a network connection.
3. Keep English and Italian text together. Check both choices, larger text and system transparency settings.
4. Run the [validation steps](docs/testing.md) and report which platforms you tested.

Do not commit signing materials, private sources, scraped video libraries, tracking code or third-party assets without permission. Keep the app usable without an account or a hosted service.
