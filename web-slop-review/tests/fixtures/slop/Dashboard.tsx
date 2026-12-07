const navItems = [
  { icon: "📊", label: "概要" },
  { icon: "🧾", label: "請求書" },
  { icon: "💴", label: "入金" },
];

export function Dashboard() {
  return (
    <div className="min-h-screen bg-gradient-to-br from-indigo-500 via-purple-500 to-pink-500">
      <aside className="backdrop-blur-md bg-white/10">
        <nav aria-label="サイドバーのナビゲーション">
          {navItems.map((item) => (
            <a key={item.label} href="#">{item.icon} {item.label}</a>
          ))}
        </nav>
      </aside>
      <section className="border-l-4 border-amber-500 rounded-xl p-4">
        <h2 className="tracking-widest">入金ダッシュボード</h2>
        <p className="hero-copy">数字を、もっと身近に。</p>
      </section>
    </div>
  );
}
