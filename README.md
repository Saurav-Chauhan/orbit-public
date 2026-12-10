# Orbit

Orbit connects approved machines and tools in one private workspace.

This repository contains only Orbit's public website, user guides and brand assets. It does not contain the Orbit
product implementation.

## Public pages

- `index.html` — product introduction
- `install.html` — download, verify and install
- `manual.html` — chapter-based product manual
- `use.html` — connect and use a machine
- `help.html` — update, remove and troubleshoot

The site is deployed with GitHub Pages through `.github/workflows/pages.yml`.

Visit the public site at https://saurav-chauhan.github.io/orbit-public/ and the working Orbit portal at
https://orbit-huddle.sauravch1.workers.dev/.

## Release files

Download release files only from links published on Orbit's website. Before installation, verify the published
checksum and signature. The private key for package signing is never stored in this repository.

Windows users should prefer `orbit-node-0.1.0-windows-test.zip`. It contains the MSI, verifier, public test
certificate, checksum and one setup helper.

## Manual policy

Add new user capabilities as manual chapters. Describe supported outcomes, required approval, limitations and
recovery. Do not publish internal paths, service topology, private contracts, signing keys, source layout or operator
credentials here. Keep those details in the private operator manual.

## Brand assets

Use `icon.svg` and `favicon.svg` without changing their proportions or colors. Do not imply that an unapproved
product is made or endorsed by Orbit.

Written website content is licensed under Creative Commons Attribution 4.0. Orbit product binaries retain their
separate release terms.
