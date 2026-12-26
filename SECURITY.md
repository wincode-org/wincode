# Security Policy

winCode is pre-alpha. Only the latest [release](https://github.com/wincode-org/wincode/releases) gets security fixes, and a fix comes as a new release.

## Reporting a vulnerability

Please do not open a public issue. The only reporting channel is GitHub's private vulnerability reporting: go to the **Security** tab of this repository and choose **Report a vulnerability**. A project mailbox will be added later.

Include what you found, how to reproduce it, and the version and commit that `wincode --version` prints. We aim to acknowledge reports within 7 days.

## Scope

Of particular interest: handling of Apple credentials (App Store Connect API keys, certificates, provisioning profiles, session tokens), code signing, and anything that could leak or mis-sign user secrets.

## Never post secrets

If you accidentally commit or paste a `.p8`, `.p12`, certificate, or token anywhere in this project, revoke it with Apple immediately, then tell us.
