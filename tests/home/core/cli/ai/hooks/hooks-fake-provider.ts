// Test model: one bash call (FAKE_BASH), then a text reply that says whether a hook's context reached it.
import { type AssistantMessage, createAssistantMessageEventStream } from "@earendil-works/pi-ai";
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

export default function (pi: ExtensionAPI) {
	pi.registerProvider("fake", {
		baseUrl: "http://127.0.0.1:9",
		apiKey: "unused",
		api: "fake-api",
		models: [
			{
				id: "echo",
				name: "Echo",
				reasoning: false,
				input: ["text"],
				cost: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0 },
				contextWindow: 100000,
				maxTokens: 1000,
			},
		],
		streamSimple: (model, context) => {
			const stream = createAssistantMessageEventStream();
			const output: AssistantMessage = {
				role: "assistant",
				content: [],
				api: model.api,
				provider: model.provider,
				model: model.id,
				usage: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0, totalTokens: 0, cost: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0, total: 0 } },
				stopReason: "pending",
				timestamp: Date.now(),
			};
			const seen = JSON.stringify(context);
			setTimeout(() => {
				stream.push({ type: "start", partial: output });
				if (process.env.FAKE_BASH && !seen.includes('"toolResult"')) {
					const toolCall = { type: "toolCall" as const, id: "call_1", name: "bash", arguments: { command: process.env.FAKE_BASH } };
					output.content.push(toolCall);
					stream.push({ type: "toolcall_start", contentIndex: 0, partial: output });
					stream.push({ type: "toolcall_end", contentIndex: 0, toolCall, partial: output });
					output.stopReason = "toolUse";
					stream.push({ type: "done", reason: "toolUse", message: output });
				} else {
					const text = seen.includes("HOOK-CONTEXT") ? "saw the hook's context" : "no context";
					output.content.push({ type: "text", text });
					stream.push({ type: "text_start", contentIndex: 0, partial: output });
					stream.push({ type: "text_delta", contentIndex: 0, delta: text, partial: output });
					stream.push({ type: "text_end", contentIndex: 0, content: text, partial: output });
					output.stopReason = "stop";
					stream.push({ type: "done", reason: "stop", message: output });
				}
				stream.end();
			}, 10);
			return stream;
		},
	});
}
