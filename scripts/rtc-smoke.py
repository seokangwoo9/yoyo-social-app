"""Use sandbox participants and a generated tone. No microphone or speakers."""
import asyncio
import json
import math
import os
from array import array
from urllib.request import Request, urlopen
from livekit import rtc

HOST = "host.docker.internal" if os.environ.get("TEST_DOCKER") else "127.0.0.1"
PORT = int(os.environ.get("TEST_API_PORT", "13000"))
BASE = f"http://{HOST}:{PORT}/api/v1/"


def api(path, body=None, token=None):
    data = json.dumps(body).encode() if body is not None else None
    headers = {"Content-Type": "application/json"}
    if token:
        headers["Authorization"] = "Bearer " + token
    with urlopen(Request(BASE + path, data=data, headers=headers), timeout=10) as response:
        return json.load(response)


async def tone(host, receiver, check_speaker=False):
    stream_ready = asyncio.get_running_loop().create_future()
    active = set()
    speaker = host.local_participant.identity

    def watch(room):
        def changed(speakers):
            if any(p.identity == speaker for p in speakers):
                active.add(room.local_participant.identity)
            else:
                active.discard(room.local_participant.identity)
        room.on("active_speakers_changed", changed)
        return changed

    observers = [(room, watch(room)) for room in (host, receiver)] if check_speaker else []

    @receiver.on("track_subscribed")
    def subscribe(track, _publication, _participant):
        if track.kind == rtc.TrackKind.KIND_AUDIO and not stream_ready.done():
            stream_ready.set_result(rtc.AudioStream(track))

    source = rtc.AudioSource(48000, 1)
    track = rtc.LocalAudioTrack.create_audio_track("sandbox-tone", source)
    pub = await host.local_participant.publish_track(
        track, rtc.TrackPublishOptions(source=rtc.TrackSource.SOURCE_MICROPHONE)
    )
    print("Audio track published", flush=True)

    async def receive():
        stream = await stream_ready
        try:
            frames = 0
            async for event in stream:
                if max(event.frame.data) > 400:
                    frames += 1
                if frames >= 8:
                    print("Decoded 8 non-silent audio frames", flush=True)
                    return
            raise AssertionError("stream ended before receiving audio")
        finally:
            await stream.aclose()

    task = asyncio.create_task(receive())
    try:
        # 600 Hz, two channels are never opened on the physical machine.
        frame = rtc.AudioFrame(array("h", [int(5000 * math.sin(math.pi*i/40)) for i in range(480)]).tobytes(),48000,1,480)
        for _ in range(600):
            await source.capture_frame(frame)
            if task.done() and len(active) == len(observers):
                break
        await asyncio.wait_for(task, 4)
        if check_speaker:
            assert len(active) == 2, f"Missing active speaker {speaker} on one or both clients: {active}"
            silence = rtc.AudioFrame(bytes(960), 48000, 1, 480)
            for _ in range(450):
                await source.capture_frame(silence)
                if not active:
                    break
            assert not active, f"Speaker {speaker} still active on: {active}"
            print("Local and remote both observed speech and silence:", speaker, flush=True)
    finally:
        for room, callback in observers:
            room.off("active_speakers_changed", callback)
        if not task.done():
            task.cancel()
        await host.local_participant.unpublish_track(pub.sid)
        await source.aclose()


async def run():
    host = rtc.Room()
    listener = rtc.Room()
    a = api("auth/sandbox", {"id":"momo-001"})["token"]
    b = api("auth/sandbox", {"id":"lin-002"})["token"]
    key = None
    try:
        key = "rooms/" + api("rooms", {"title":"RTC integration test","freeMic":False},a)["id"]
        api(key + "/join", {},b)
        speaker_token = api(key + "/token", {},a)
        guest_token = api(key + "/token", {},b)
        assert speaker_token["canPublish"] and not guest_token["canPublish"]
        url = speaker_token["url"].replace("127.0.0.1", HOST)
        await asyncio.gather(host.connect(url, speaker_token["token"]),
                             listener.connect(url,guest_token["token"]))
        print("Both test clients connected",flush=True)
        await tone(host, listener, check_speaker=True)
        api(key + "/control",{"action":"seat","seat":1},b)
        api(key + "/control",{"action":"accept","peer":"lin-002"},a)
        assert api(key+"/token",{},b)["canPublish"]
        await tone(listener, host, check_speaker=True)
        api(key + "/control",{"action":"down"},b)
        assert not api(key+"/token",{},b)["canPublish"]
        print("Mic promotion, return audio and demotion OK",flush=True)
    finally:
        await asyncio.gather(listener.disconnect(),host.disconnect(),return_exceptions=True)
        if key:
            api(key + "/control", {"action":"close"},a)
        api("auth/logout", {},a)
        api("auth/logout", {},b)


async def video(host, receiver):
    ready = asyncio.get_running_loop().create_future()

    @receiver.on("track_subscribed")
    def subscribe(track, _publication, _participant):
        if track.kind == rtc.TrackKind.KIND_VIDEO and not ready.done():
            ready.set_result(rtc.VideoStream(track))

    source = rtc.VideoSource(320, 180)
    track = rtc.LocalVideoTrack.create_video_track("test-pattern", source)
    publication = await host.local_participant.publish_track(
        track, rtc.TrackPublishOptions(source=rtc.TrackSource.SOURCE_CAMERA)
    )

    async def receive():
        stream = await ready
        try:
            count = 0
            async for event in stream:
                assert event.frame.width > 0 and event.frame.height > 0
                count += 1
                if count >= 8:
                    print("Decoded 8 video frames", flush=True)
                    return
            raise AssertionError("video stream ended early")
        finally:
            await stream.aclose()

    task = asyncio.create_task(receive())
    try:
        for n in range(100):
            pixels = bytes([30 + n, 100, 190, 255]) * (320 * 180)
            source.capture_frame(rtc.VideoFrame(320, 180, rtc.VideoBufferType.RGBA, pixels))
            await asyncio.sleep(0.065)
            if task.done():
                break
        await asyncio.wait_for(task, 4)
    finally:
        if not task.done():
            task.cancel()
        await host.local_participant.unpublish_track(publication.sid)
        await source.aclose()


async def video_call():
    # Only run against the temporary test server started by rtc-test.cjs.
    assert PORT == 13001
    caller, recipient = rtc.Room(), rtc.Room()
    first = api("auth/sandbox", {"id": "momo-001"})["token"]
    second = api("auth/sandbox", {"id": "lin-002"})["token"]
    key = None
    try:
        dialog = api("dialogs/lin-002", {}, first)["id"]
        key = "calls/" + api("chats/" + dialog + "/call", {"mode": "video"}, first)["id"]
        api(key + "/action", {"action": "accept"}, second)
        a = api(key + "/token", {}, first)
        b = api(key + "/token", {}, second)
        url = a["url"].replace("127.0.0.1", HOST)
        await asyncio.gather(caller.connect(url, a["token"]), recipient.connect(url, b["token"]))
        await asyncio.gather(tone(caller, recipient), video(recipient, caller))
        await video(caller, recipient)
        print("Two-way call video and audio OK", flush=True)
    finally:
        await asyncio.gather(caller.disconnect(), recipient.disconnect(), return_exceptions=True)
        if key:
            api(key + "/action", {"action": "end"}, first)
        api("auth/logout", {}, first)
        api("auth/logout", {}, second)


async def main():
    await asyncio.wait_for(run(), 50)
    if PORT == 13001:
        await asyncio.wait_for(video_call(), 45)

if __name__ == "__main__":
    asyncio.run(main())
