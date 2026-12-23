import { Injectable, ServiceUnavailableException } from '@nestjs/common';
import {
  AccessToken,
  RoomServiceClient,
  ServerError,
  TrackSource,
} from 'livekit-server-sdk';
import { existsSync } from 'node:fs';
import { resolve } from 'node:path';
import { DatabaseService, sandbox } from '../database/database.service';
import { one } from '../common';

@Injectable()
export class RtcService {
  private client?: RoomServiceClient;
  constructor(private db: DatabaseService) {
    const file = resolve(process.cwd(), '../../.env.rtc');
    if (sandbox && existsSync(file) && process.env.NODE_ENV !== 'test')
      process.loadEnvFile(file);
    const {
      LIVEKIT_API_KEY: key,
      LIVEKIT_API_SECRET: secret,
      LIVEKIT_URL: url,
    } = process.env;
    if (key && secret && url)
      this.client = new RoomServiceClient(url, key, secret, {
        requestTimeout: 4,
        failover: false,
      });
  }
  get ready() {
    return !!this.client;
  }
  async token(id: string, room: string, publish: boolean, video = false) {
    if (!this.client)
      throw new ServiceUnavailableException(
        '实时语音服务尚未配置，仍可使用文字聊天',
      );
    const { display_name } = await one<{ display_name: string }>(
      this.db,
      'select display_name from users where id=$1',
      [id],
    );
    const token = new AccessToken(
      process.env.LIVEKIT_API_KEY,
      process.env.LIVEKIT_API_SECRET,
      { identity: id, name: display_name, ttl: 90 },
    );
    token.addGrant({
      roomJoin: true,
      room,
      canSubscribe: true,
      canPublish: publish,
      canPublishData: false,
      ...(publish
        ? {
            canPublishSources: video
              ? [TrackSource.MICROPHONE, TrackSource.CAMERA]
              : [TrackSource.MICROPHONE],
          }
        : {}),
    });
    const url = (
      process.env.LIVEKIT_PUBLIC_URL ??
      process.env.LIVEKIT_URL ??
      ''
    ).replace(/^http/, 'ws');
    return { url, token: await token.toJwt(), canPublish: publish };
  }

  async moderate(
    room: string,
    action: 'close' | 'remove' | 'listen' | 'speak',
    member = '',
  ) {
    if (!this.client) return;
    try {
      if (action === 'close') await this.client.deleteRoom(room);
      else if (action === 'remove')
        await this.client.removeParticipant(room, member);
      else
        await this.client.updateParticipant(room, member, {
          permission: {
            canPublish: action === 'speak',
            canSubscribe: true,
            canPublishData: false,
            canPublishSources:
              action === 'speak' ? [TrackSource.MICROPHONE] : [],
          },
        });
    } catch (e) {
      // A participant can leave the media channel before the HTTP request arrives.
      if (
        e instanceof ServerError &&
        (e.status === 404 || e.code === 'not_found')
      )
        return;
      throw new ServiceUnavailableException('语音服务暂时无法连接，请稍后重试');
    }
  }
}
