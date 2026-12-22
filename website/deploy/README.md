# Deploying `jawhar.alphafoundr.com`

The Jawhar marketing site and `/api/proxy` endpoint are packaged for **Cloudflare Workers with Static Assets** (`wrangler.jsonc` + `worker/index.js`).

## How it works

- `npm run build:cf` runs `scripts/build-cf.mjs`, which sets `NEXT_EXPORT=1` (enabling `output: 'export'` and `images: { unoptimized: true }` in `next.config.mjs`) and temporarily moves `app/api/` aside so Next.js emits every page as static files in `website/out/`.
- `app/api/proxy/route.js` stays in place for local development (`npm run dev`) and legacy standalone builds (`npm run build`).
- In production on Cloudflare Workers, `wrangler.jsonc` binds `./out` to `env.ASSETS` with `run_worker_first: ["/api/*"]`.
- `worker/index.js` handles `/api/proxy` (`OPTIONS`, `GET`, `POST`) with the exact SSRF allow-list, private/loopback IP blocks, auth-header filtering, and CORS headers from `app/api/proxy/route.js`, and forwards all other requests to `env.ASSETS.fetch(request)`.

## Prerequisites

- Node.js 20+
- Authenticated Wrangler CLI (`npx wrangler whoami`) with access to the Cloudflare account hosting `alphafoundr.com`

## Local verification

From `website/`:

```bash
npm ci
npm run build:cf
npm run lint
npm run check:content
npm run test:proxy
```

To preview the Worker and static assets locally:

```bash
npx wrangler dev
```

## Deploy to Cloudflare Workers

From `website/`:

```bash
npm run deploy:cf
```

This runs `npm run build:cf` and `npx wrangler deploy`, attaching the custom domain `jawhar.alphafoundr.com` defined in `wrangler.jsonc`.

## Legacy container deploy (`apex-temp`)

`deploy.sh` and `compose.yml` belong to the previous Node Docker deployment on `apex-temp`. That server was shut down on 2026-12-21 and the site runs on Cloudflare Workers since 2026-12-13, so do not run them.
