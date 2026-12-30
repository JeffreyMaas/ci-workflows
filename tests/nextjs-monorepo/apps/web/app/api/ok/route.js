// Checked by lint.yml: proves the workspace package is bundled.
import { check } from "@test/check";
export const dynamic = "force-dynamic";
export function GET() {
  return new Response(check);
}
