# Static site deployment

The `CI` workflow runs tests and a frontend build for pull requests. A push to `main` deploys that build to the `production` GitHub Environment. The site is uploaded into a commit-specific release directory, and OpenResty serves the `current` symlink. A failed HTTP smoke check restores the previous release.

## 1Panel and OpenResty

Create a dedicated static website for Kandle, preferably on its own subdomain. Use the site's actual host-side directory from 1Panel as `DEPLOY_ROOT`, for example `/srv/www/kandle`. Do not reuse another website's document root.

Create `DEPLOY_ROOT/releases` and configure the website document root as `DEPLOY_ROOT/current`. The `current` path is created by the first deployment. The SSH account needs permission to create release directories and replace that symlink. If OpenResty runs in a container, the path configured as the document root must also be visible inside the container through its bind mount.

Configure DNS and HTTPS for the site before enabling the first deployment. The site is built for the origin root, so use a dedicated hostname such as `https://charts.example.com` rather than a subdirectory URL.

## GitHub production environment

In the repository, create **Settings → Environments → production** and add these environment variables:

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

Protect `main` by requiring pull requests and the `CI / test` and `CI / docker` checks. The deployment job runs only after a commit reaches `main`. It does not run for pull requests or feature-branch pushes.

Once the environment variables, secrets, DNS, HTTPS and 1Panel document root are ready, merge a small change to `main` to trigger the first deployment. GitHub Actions shows the deployed URL on the `production` environment.
