import { Client as ObjectStore } from 'minio';
import { mkdir, open, unlink, writeFile } from 'node:fs/promises';
import { join, resolve } from 'node:path';

export function objectStore() {
  if (process.env.MEDIA_STORE !== 'minio') return;
  const { MINIO_ROOT_USER, MINIO_ROOT_PASSWORD } = process.env;
  if (!MINIO_ROOT_USER || !MINIO_ROOT_PASSWORD)
    throw new Error('Missing MinIO credentials');
  return new ObjectStore({
    endPoint: process.env.MINIO_HOST ?? '127.0.0.1',
    port: Number(process.env.MINIO_PORT ?? 9100),
    useSSL: process.env.MINIO_TLS === 'true',
    accessKey: MINIO_ROOT_USER,
    secretKey: MINIO_ROOT_PASSWORD,
  });
}

export class ContentFiles {
  private readonly root = resolve(
    process.env.CONTENT_ASSET_ROOT ??
      process.env.DECORATION_ASSET_ROOT ??
      '.content-assets',
    process.env.YOYO_TEST_SCHEMA ?? '',
  );
  private readonly store = objectStore();
  private readonly bucket = process.env.CONTENT_BUCKET ?? 'yoyo-content';
  private ready = false;

  async put(id: string, bytes: Buffer, mime: string) {
    const key = 'uploads/' + id;
    if (this.store) {
      if (!this.ready) {
        if (!(await this.store.bucketExists(this.bucket))) {
          try {
            await this.store.makeBucket(this.bucket);
          } catch (e) {
            if (!(await this.store.bucketExists(this.bucket))) throw e;
          }
        }
        this.ready = true;
      }
      await this.store.putObject(this.bucket, key, bytes, bytes.length, {
        'Content-Type': mime,
      });
    } else {
      await mkdir(join(this.root, 'uploads'), { recursive: true });
      await writeFile(join(this.root, key), bytes, { flag: 'wx' });
    }
    return key;
  }
  async get(key: string) {
    if (!/^uploads\/[a-f0-9-]{36}$/.test(key))
      throw new Error('invalid asset reference');
    return this.store
      ? this.store.getObject(this.bucket, key)
      : (await open(join(this.root, key), 'r')).createReadStream();
  }
  async discard(key: string) {
    if (!/^uploads\/[a-f0-9-]{36}$/.test(key))
      throw new Error('invalid asset reference');
    if (this.store) await this.store.removeObject(this.bucket, key);
    else await unlink(join(this.root, key));
  }
}
