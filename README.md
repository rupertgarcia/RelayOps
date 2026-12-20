# RelayOps

Real-time, multi-tenant service operations platform. The full README is written in Slice 10.

## Dev setup

    corepack enable
    pnpm install
    cp .env.example .env
    pnpm infra:up
    pnpm dev

- API: http://localhost:4000/api/v1/health/live
- Web: http://localhost:3000

## Checks

    pnpm lint && pnpm prisma:validate && pnpm test && pnpm build
