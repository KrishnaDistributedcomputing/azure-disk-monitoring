'use client';

import Link from 'next/link';

export default function SkuExplorerPage() {
  return (
    <div className="flex flex-col h-screen bg-slate-900">
      {/* Header */}
      <header className="flex items-center gap-4 px-5 py-3 border-b border-slate-700 bg-slate-800/80 backdrop-blur-sm flex-shrink-0">
        <Link
          href="/"
          className="flex items-center gap-2 px-3 py-1.5 rounded-lg bg-slate-700/60 hover:bg-slate-600/60 text-slate-300 hover:text-white transition-colors text-sm font-medium"
        >
          <span>←</span> Home
        </Link>
        <div className="flex items-center gap-3">
          <span className="text-xl">🖥️</span>
          <div>
            <h1 className="text-base font-semibold text-white">VM SKU Explorer</h1>
            <p className="text-xs text-slate-400">US region availability, pricing, and series analysis</p>
          </div>
        </div>
        <div className="ml-auto flex items-center gap-3">
          <Link href="/services" className="text-xs text-slate-400 hover:text-white transition-colors">Service Explorer →</Link>
          <Link href="/finops" className="text-xs text-slate-400 hover:text-white transition-colors">Disk FinOps →</Link>
        </div>
      </header>

      {/* Embedded SKU Explorer */}
      <iframe
        src="/sku-alternate-explorer.html"
        className="flex-1 w-full border-0"
        title="Azure VM SKU Explorer"
      />
    </div>
  );
}
