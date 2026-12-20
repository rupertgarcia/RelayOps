import { ROLES } from '@relayops/shared';

export default function Home() {
  return (
    <main className="mx-auto max-w-2xl p-8">
      <h1 className="text-3xl font-semibold">RelayOps</h1>
      <p className="mt-2 text-sm text-neutral-600">
        Slice 0 scaffold. Roles imported from @relayops/shared:
      </p>
      <ul className="mt-4 list-disc pl-6">
        {ROLES.map((role) => (
          <li key={role}>{role}</li>
        ))}
      </ul>
    </main>
  );
}
