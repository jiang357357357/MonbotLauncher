"""Group queue acknowledgements finish the real chat future without visible output."""
import asyncio
import unittest
from unittest.mock import AsyncMock, Mock

import nonebot
from nonebot.adapters.onebot.v11 import GroupMessageEvent, Message

try:
    nonebot.get_driver()
except ValueError:
    nonebot.init(driver="~websockets")

from src.plugins.BotCore.external.monCore.api.moncore_api import MonCoreAPI
from src.plugins.BotCore.external.monCore.client.ws.websocket import WebSocketClient
from src.plugins.BotCore.core.business.message.base_message_service import BaseMessageService


class GroupQueueAckTests(unittest.IsolatedAsyncioTestCase):
    async def exercise(self, notice="", malformed=False):
        client = WebSocketClient("ws://test.invalid/ws")
        api = MonCoreAPI(client)
        outgoing = asyncio.Queue()
        async def send(message):
            await outgoing.put(message)
            return True
        client.send = AsyncMock(side_effect=send)
        api.store_message = AsyncMock(return_value=True)
        napcat = Mock()
        napcat.send_group_images = AsyncMock()
        napcat.send_text_message = AsyncMock()
        service = BaseMessageService(Mock(), Mock(), napcat)
        service._ensure_moncore_api = AsyncMock(return_value=api)
        service._build_text_message = AsyncMock(return_value=Message(notice or "正常回答"))
        text = Message("@助手 问题")
        event = GroupMessageEvent.model_construct(self_id=10001, user_id=20002, group_id=30003,
            message_id=77, message=text, original_message=text, to_me=True)
        task = asyncio.create_task(service._store_and_request_reply(event, "group-fixture"))
        try:
            sent = await asyncio.wait_for(outgoing.get(), 1)
            request_id = sent["data"]["request_id"]
            if malformed:
                callback = AsyncMock()
                api.reply_callbacks.append(callback)
                for data in ({"request_id": "unknown", "content": "", "queued_group_input": True},
                             {"request_id": request_id, "content": ""},
                             {"request_id": request_id, "content": "", "queued_group_input": "true"}):
                    await client._handle_message({"command": "reply", "data": data})
                    self.assertFalse(task.done())
                    self.assertIn(request_id, api.pending_requests)
                callback.assert_not_awaited()
            await client._handle_message({"command": "reply", "data": {
                "request_id": request_id, "content": notice, "images_base64": [], "queued_group_input": True}})
            result = await asyncio.wait_for(task, 1)
            self.assertFalse(api.pending_requests)
            self.assertFalse(api.pending_chat_modes)
            napcat.send_group_images.assert_not_awaited()
            napcat.send_text_message.assert_not_awaited()
            return result, service._build_text_message
        finally:
            if not task.done():
                task.cancel()
            await asyncio.gather(task, return_exceptions=True)

    async def test_idle_ack_finishes_wait_without_text_image_or_later_timeout(self):
        result, build = await self.exercise()
        self.assertIsNone(result)
        build.assert_not_awaited()

    async def test_busy_ack_returns_one_text_notice_without_a_card(self):
        text = "【测试助手】当前群聊正忙，已排队，完成后会发送结果。"
        result, build = await self.exercise(text)
        self.assertEqual(result.extract_plain_text(), text)
        build.assert_awaited_once()

    async def test_unknown_or_unmarked_empty_reply_cannot_consume_another_request(self):
        result, build = await self.exercise(malformed=True)
        self.assertIsNone(result)
        build.assert_not_awaited()
