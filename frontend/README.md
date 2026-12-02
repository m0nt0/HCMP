# HCMP frontend

React 19 + TypeScript + Vite single-page app, served by IRIS from the `%ZHCMP.Web.Assets` class.

```
npm ci
npm run build     # tsc + vite build, then checks the bundle loads nothing from the internet
npm run lint
node --test scripts/*.test.mjs
```

`scripts/deploy-frontend.sh` (repo root) builds and loads the bundle into a running lab container.
See the [main README](../README.md) and [doc/install.md](../doc/install.md) for the full dev loop.
