/** @type {import('next').NextConfig} */
const isStaticExport = process.env.NEXT_EXPORT === '1';

const nextConfig = isStaticExport
  ? {
      // Static export for Cloudflare Workers with Static Assets (output in ./out).
      output: 'export',
      images: { unoptimized: true },
    }
  : {
      // Standalone output: the site runs as a small Node container on apex-temp.
      output: 'standalone',
    };

export default nextConfig;
