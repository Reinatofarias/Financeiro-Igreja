import Link from "next/link";
import type { ReactNode } from "react";
import { signOut } from "@/app/auth-actions";
import { ChurchVoice, MayDeleteProvider } from "@/components/church";
import { InstallListener } from "@/components/install-tip";
import { brandStyle } from "@/lib/church";
import { getChurchInfo } from "@/lib/church-server";
import { UnitSwitch, type Unit } from "@/components/unit-picker";
import { Icon, MobileNav, NavLinks, type NavGroup } from "@/components/nav-links";

/** Moldura das telas: menu lateral no computador, topo e barra de baixo no celular. */
export async function Shell({ area, groups, search, userName, userRole, units = [], unit = null, mayDelete = true, children }: { area: string; groups: NavGroup[]; search?: boolean; userName: string; userRole: string; units?: Unit[]; unit?: string | null; mayDelete?: boolean; children: ReactNode }) {
  const church = await getChurchInfo();
  const menu: NavGroup[] = [...groups, { label: "Você", items: [{ href: "/360/conta", label: "Minha conta", icon: "user" }] }];
  const initials = userName
    .split(/[\s@.]+/)
    .filter(Boolean)
    .slice(0, 2)
    .map((w) => w[0]?.toUpperCase())
    .join("");
  return (
    <div className="min-h-screen lg:flex" style={brandStyle(church.color)}>
      <header className="no-print sticky top-0 z-30 flex items-center justify-between gap-3 bg-gradient-to-r from-brand to-brand-deep px-4 pb-3 pt-[calc(0.75rem+env(safe-area-inset-top))] text-white lg:hidden">
        <Logo className="h-8" />
        <div className="flex min-w-0 items-center gap-1">
          {units.length > 1 ? <UnitSwitch units={units} unit={unit} className="max-w-44" /> : <p className="truncate text-xs font-medium text-white/75">{area}</p>}
          {search && <Link href="/360/buscar" aria-label="Buscar" className="-my-2 -mr-2 grid h-11 w-11 shrink-0 place-items-center rounded-lg hover:bg-white/10"><Icon name="search" className="h-5 w-5" /></Link>}
        </div>
      </header>

      <aside className="no-print hidden bg-gradient-to-b from-brand to-brand-deep text-white lg:sticky lg:top-0 lg:flex lg:h-screen lg:w-64 lg:shrink-0 lg:flex-col lg:overflow-y-auto">
        <div className="px-5 pb-5 pt-6">
          <Logo className="h-10" />
        </div>
        {units.length > 1 && <UnitSwitch units={units} unit={unit} className="mx-3 mb-4" />}
        {search && (
          <form action="/360/buscar" role="search" className="relative mx-3 mb-4">
            <Icon name="search" className="pointer-events-none absolute left-3 top-1/2 h-4 w-4 -translate-y-1/2 text-white/60" />
            <input name="q" type="search" minLength={2} placeholder="Buscar" aria-label="Buscar em tudo" className="min-h-10 w-full rounded-lg bg-black/15 pl-9 pr-3 text-sm text-white placeholder:text-white/60" />
          </form>
        )}
        <nav className="px-3 pb-4" aria-label="Principal">
          <NavLinks groups={menu} />
        </nav>
        <div className="mx-3 mb-4 mt-auto flex items-center gap-3 rounded-lg bg-black/15 p-3 text-sm">
          <span className="grid h-8 w-8 shrink-0 place-items-center rounded-full bg-white/20 text-xs font-semibold">{initials || "?"}</span>
          <div className="min-w-0 flex-1">
            <p className="truncate font-medium">{userName}</p>
            <p className="truncate text-xs text-white/60">{userRole}</p>
          </div>
          <form action={signOut}>
            <button className="min-h-10 rounded-md px-2 text-xs text-white/80 hover:bg-white/10">Sair</button>
          </form>
        </div>
      </aside>

      <main className="min-w-0 flex-1 px-4 pb-[calc(96px+env(safe-area-inset-bottom))] pt-5 sm:px-6 lg:px-10 lg:py-8">
        <div className="mx-auto max-w-6xl space-y-5"><ChurchVoice name={church.name} messages={church.messages}><MayDeleteProvider value={mayDelete}>{children}</MayDeleteProvider></ChurchVoice></div>
      </main>

      <InstallListener />
      <MobileNav groups={menu} signOut={signOut} />
    </div>
  );
}

function Logo({ className }: { className: string }) {
  // eslint-disable-next-line @next/next/no-img-element -- SVG próprio, sem o que otimizar
  return <img src="/360/brand/proclamai360-claro.svg" alt="Proclamai360" width={1216} height={236} className={`${className} w-auto`} />;
}
