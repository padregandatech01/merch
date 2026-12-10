import type { NextConfig } from "next";

// Auth pages require request-time cookies. Do not prerender them.
const nextConfig: NextConfig = { experimental: { serverActions: { bodySizeLimit: '4.25mb' } } };

export default nextConfig;
