"""Project AirSim 无头冒烟：起飞 / 移动 / 降落 / 相机取图。

用法（Blocks 已在 -RenderOffScreen 下运行时）:
    PAS_OUT=/tmp/pas-smoke python scripts/smoke.py
"""

import asyncio
import json
import os
import sys

import cv2
import numpy as np

from projectairsim import Drone, ProjectAirSimClient, World
from projectairsim.utils import unpack_image

OUT = os.environ.get("PAS_OUT", "/tmp/pas-smoke")


def first_frame(store, key):
    def callback(_, image):
        if key in store:
            return
        if not image or not image.get("data"):
            return
        try:
            store[key] = unpack_image(image)
        except Exception as err:  # noqa: BLE001
            print(f"[smoke] unpack {key} failed: {err}", file=sys.stderr)

    return callback


def save(name, array):
    if array is None:
        return False
    path = os.path.join(OUT, name)
    if array.ndim == 2:
        np.save(path + ".npy", array)
    else:
        cv2.imwrite(path, array)
    return True


async def main():
    os.makedirs(OUT, exist_ok=True)
    summary = {"out": OUT, "steps": [], "images": {}}

    client = ProjectAirSimClient()
    client.connect()
    try:
        world = World(client, "scene_basic_drone.jsonc", delay_after_load_sec=3)
        drone = Drone(client, world, "Drone1")

        frames = {}
        client.subscribe(drone.sensors["Chase"]["scene_camera"], first_frame(frames, "chase"))
        client.subscribe(drone.sensors["DownCamera"]["scene_camera"], first_frame(frames, "rgb"))
        client.subscribe(drone.sensors["DownCamera"]["depth_camera"], first_frame(frames, "depth"))

        await asyncio.sleep(2.0)

        drone.enable_api_control()
        drone.arm()
        summary["steps"].append("arm")

        await drone.takeoff_async()
        summary["steps"].append("takeoff")

        task = await drone.move_by_velocity_async(
            v_north=1.0, v_east=0.0, v_down=0.0, duration=3.0
        )
        await task
        summary["steps"].append("move")

        task = await drone.land_async()
        await task
        summary["steps"].append("land")

        drone.disarm()
        drone.disable_api_control()
        await asyncio.sleep(1.0)

        for key, file_name in (
            ("chase", "chase.png"),
            ("rgb", "down_rgb.png"),
            ("depth", "down_depth.png"),
        ):
            frame = frames.get(key)
            if frame is None:
                summary["images"][key] = "missing"
                continue
            ok = save(file_name, frame)
            summary["images"][key] = {
                "saved": ok,
                "shape": list(np.asarray(frame).shape),
                "dtype": str(np.asarray(frame).dtype),
            }
    finally:
        client.disconnect()

    print(json.dumps(summary, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    asyncio.run(main())
