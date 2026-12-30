# Tempo

**Latest release:** [Tempo 1.10.3](https://github.com/animecharacters682-afk/Tempo/releases/tag/v1.10.3)

Private source repository for the Tempo desktop macro application.

## Project

Tempo is a desktop workspace for creating, organizing, importing and managing Roblox Rivals macros. The app uses a geometric **T** mark and Tempo branding throughout the interface.

## Build

The Windows and macOS/Linux GitHub Actions workflows build the app from the included source pack, apply the maintained UI and performance patches, run tests, and upload platform artifacts only after successful checks.

## Macro files

The app's import action is labelled **Import Macro** and the picker uses the neutral **Macro files** label. New shared files use the `.tempo` extension. Existing `.lore` macro files remain readable for compatibility; that compatibility detail does not brand the app.

## Owner Dashboard

The private Owner Dashboard is shown only when the API confirms that the signed-in account has admin access. The API remains the authority for every edit, pin and delete operation. No owner account ID or secret is embedded in the desktop client.

## Keep private

Never commit bot tokens, `.env` files, database passwords, API secrets, activation codes, or personal macro data. The desktop app should contain only the public API URL, not a shared bot secret.

## Third-party source and licensing

Tempo is currently a modified derivative, not a clean-room rewrite. It includes a modified desktop source derived in part from the supplied upstream macro application. Preserve the original MIT license and attribution notices included with the source. The supplied source package also records an upstream no-sale restriction; until written permission or qualified legal clarification is obtained, do not sell or commercially distribute this derivative or include it in a paid bundle.

A new product name, logo, interface, disclaimer or credits page does not remove copyright in reused source code. Any clean-room implementation must independently replace all derived expressive code and assets, followed by a source-origin audit and dependency-license review. Obtain qualified legal advice or written permission from the relevant rights holder before any paid distribution.
