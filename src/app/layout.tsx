import type { Metadata, Viewport } from "next";
import "./globals.css";

export const metadata: Metadata = {
  title: "River Fit",
  description: "Aplikasi membership & kasir River Fit — Fight for Fit",
  manifest: "/manifest.webmanifest",
  icons: { icon: "/img/icon-192.png", apple: "/img/icon-192.png" },
  appleWebApp: { capable: true, title: "River Fit", statusBarStyle: "black-translucent" },
};

export const viewport: Viewport = { themeColor: "#0e1b45", width: "device-width", initialScale: 1 };

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="id">
      <head>
        <link rel="preconnect" href="https://fonts.googleapis.com" />
        <link rel="preconnect" href="https://fonts.gstatic.com" crossOrigin="" />
        {/* eslint-disable-next-line @next/next/no-page-custom-font */}
        <link
          href="https://fonts.googleapis.com/css2?family=Barlow+Condensed:wght@600;700&family=Inter:wght@400;500;600;700&display=swap"
          rel="stylesheet"
        />
      </head>
      <body className="antialiased">{children}</body>
    </html>
  );
}
