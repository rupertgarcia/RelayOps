import { Controller, Get } from '@nestjs/common';

@Controller('health')
export class HealthController {
  /** Liveness only: the process is up. Readiness (DB + Redis) arrives in Slice 1. */
  @Get('live')
  live(): { status: 'ok' } {
    return { status: 'ok' };
  }
}
