import { assertEquals } from "jsr:@std/assert@1";
import { granted } from "./consent.ts";

Deno.test("nur ein ausdrückliches Ja zählt", () => {
  assertEquals(granted(null, "claude"), false);
  assertEquals(granted({ claude: null, voice: null }, "claude"), false);
  assertEquals(granted({ claude: false, voice: true }, "claude"), false);
  assertEquals(granted({ claude: true, voice: false }, "claude"), true);
  assertEquals(granted({ claude: true, voice: false }, "voice"), false);
  assertEquals(granted({ claude: true, voice: true }, "voice"), true);
});
