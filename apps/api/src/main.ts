import { resolve } from 'node:path';
import { Logger } from '@nestjs/common';
import { NestFactory } from '@nestjs/core';
import { config as loadDotenv } from 'dotenv';
import { AppModule } from './app.module';
import { configureApp } from './app.setup';
import { loadEnv } from './config/env';

async function bootstrap(): Promise<void> {
  // dist/main.js -> repo root. dotenv never overrides variables already set (CI, production).
  loadDotenv({ path: resolve(__dirname, '../../../.env') });
  const env = loadEnv();

  const app = await NestFactory.create(AppModule);
  configureApp(app, { corsOrigins: env.CORS_ORIGINS });
  app.enableShutdownHooks();

  await app.listen(env.PORT);
  new Logger('Bootstrap').log(`API listening on port ${env.PORT}`);
}

bootstrap().catch((error: unknown) => {
  console.error(error instanceof Error ? error.message : error);
  process.exit(1);
});
