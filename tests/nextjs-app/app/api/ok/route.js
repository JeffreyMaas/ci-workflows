// Checked by lint.yml: proves .env.production was read at build time.
export const dynamic = "force-dynamic";
export function GET() {
  return new Response(process.env.NEXT_PUBLIC_CHECK ?? "missing");
}
