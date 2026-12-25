interface Env {
  ASSETS: {
    fetch(request: Request): Promise<Response>;
  };
}

/**
 * Fallback Worker invoked only when a request does not match a static asset or
 * `_redirects` rule (default asset-first routing, `run_worker_first: false`).
 *
 * Serves `/404.html` with `Cache-Control: no-store` so missing paths under
 * `/_astro/*` or `/fonts/*` never inherit the immutable `Cache-Control` rules
 * in `public/_headers`.
 */
export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    if (request.method !== "GET" && request.method !== "HEAD") {
      return new Response(null, {
        status: 405,
        statusText: "Method Not Allowed",
        headers: {
          Allow: "GET, HEAD",
          "Cache-Control": "no-store",
        },
      });
    }

    const notFoundUrl = new URL("/404", request.url);
    const assetResponse = await env.ASSETS.fetch(
      new Request(notFoundUrl, { method: request.method }),
    );

    const headers = new Headers(assetResponse.headers);
    headers.set("Cache-Control", "no-store");
    headers.delete("ETag");
    headers.delete("CF-Cache-Status");

    return new Response(assetResponse.body, {
      status: 404,
      statusText: "Not Found",
      headers,
    });
  },
};
