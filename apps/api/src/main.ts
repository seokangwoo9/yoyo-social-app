import { NestFactory } from '@nestjs/core';
import { AppModule } from './app.module';

async function bootstrap() {
  const app = await NestFactory.create(AppModule);
  app.enableCors({
    origin: (
      process.env.ADMIN_ORIGINS ?? 'http://localhost:3001,http://127.0.0.1:3001'
    ).split(','),
  });
  app.enableShutdownHooks();
  app.setGlobalPrefix('api/v1');
  await app.listen(
    Number(process.env.PORT ?? process.env.API_PORT ?? 13000),
    process.env.API_HOST ?? '127.0.0.1',
  );
}
void bootstrap();
