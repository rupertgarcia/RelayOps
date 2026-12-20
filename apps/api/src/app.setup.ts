import type { INestApplication } from '@nestjs/common';

export const API_PREFIX = 'api/v1';

/** Shared by main.ts and the e2e tests so both run the same HTTP configuration. */
export function configureApp(app: INestApplication, options: { corsOrigins: string[] }): void {
  app.setGlobalPrefix(API_PREFIX);
  app.enableCors({ origin: options.corsOrigins, credentials: true });
}
