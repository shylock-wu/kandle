# Static site deployment

The `CI` workflow runs tests and a frontend build for pull requests. A push to `main` deploys that build to the `production` GitHub Environment. The site is uploaded into a commit-specific release directory, and OpenResty serves the `current` symlink. A failed HTTP smoke check restores the previous release.

## 1Panel and OpenResty

Create a dedicated static website for Kandle, preferably on its own subdomain. Use the site's actual host-side directory from 1Panel as `DEPLOY_ROOT`, for example `/srv/www/kandle`. Do not reuse another website's document root.

Configure the website document root as the existing OpenResty path with `/current` appended. For example, set `DEPLOY_ROOT` to `/opt/1panel/www/sites/charts.example.com/index` on the host and use `root /www/sites/charts.example.com/index/current;` if OpenResty sees the files under `/www`. The deploy script creates `releases/` and `current` inside the existing site directory. It uses a relative symlink so it works under both mount paths. The SSH account needs write access to that site directory, and OpenResty needs read and traversal access.

Configure DNS and HTTPS for the site before enabling the first deployment. The site is built for the origin root, so use a dedicated hostname such as `https://charts.example.com` rather than a subdirectory URL.

## GitHub production environment

Set `DEPLOY_ENABLED` to `true` as a repository variable under **Settings → Secrets and variables → Actions → Variables** when production is ready. The workflow checks this value before the job starts and loads the environment variables after the job has been selected.

Create **Settings → Environments → production** and add these environment variables:

| Variable | Value |
| --- | --- |
| `SSH_HOST` | Server DNS name or IPv4 address |
| `SSH_PORT` | SSH port, usually `22` |
| `SSH_USER` | Dedicated deployment account |
| `DEPLOY_ROOT` | Absolute host-side site directory used by 1Panel |
| `SITE_URL` | Public HTTPS origin, such as `https://charts.example.com` |

Add these environment secrets:

| Secret | Value |
| --- | --- |
| `SSH_PRIVATE_KEY` | Private key for the deployment account |
| `SSH_KNOWN_HOSTS` | Verified SSH host-key line for the server and port |

Install the matching public key in the deployment account's `authorized_keys`. Verify the server host-key fingerprint through a trusted server console before saving its line in `SSH_KNOWN_HOSTS`. Keep the account limited to the Kandle site directory.

## Pull requests and deployment

Protect `main` by requiring pull requests and the `CI / test` and `CI / docker` checks. The deployment job runs for pushes to `main` and manual runs against `main`. It does not run for pull requests or feature-branch pushes.

Once the environment variables, secrets, DNS, HTTPS and 1Panel document root are ready, set `DEPLOY_ENABLED` to `true` and run the `CI` workflow manually against `main`, or wait for the next push to `main`. GitHub Actions shows the deployed URL on the `production` environment.

The deploy job stays skipped until `DEPLOY_ENABLED` is set to `true`. Set it only after the other production values and secrets are in place.
