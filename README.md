# Akral POS

Browser-based POS for Akral Coffee Shop with optional Supabase multi-device sync.

## Local preview

Open `index.html` through any static server (or Netlify). When `config.js` has empty Supabase credentials, the app runs in local browser mode using `localStorage`.

## Multi-device sync with Supabase

1. Create a free project at [supabase.com](https://supabase.com) (region: Southeast Asia / Singapore).
2. Open **SQL Editor**, paste the contents of `supabase-schema.sql`, and run it once.
3. Open **Authentication → Users → Add user** and create staff accounts (email + password).
   - The **first** user created is automatically assigned the `owner` role.
   - Additional users default to `cashier` (can take orders, view history and dashboard, cannot edit menu or delete orders).
   - Owners can change staff roles later in **Settings → Staff access**.
4. Open **Project Settings → API** and copy your **Project URL** and **anon public key** into `config.js`:
   ```js
   window.AKRAL_CONFIG = {
     supabaseUrl: 'https://YOUR-PROJECT.supabase.co',
     supabaseAnonKey: 'YOUR-ANON-KEY'
   };
   ```
5. Push to GitHub or redeploy the `akral-pos` folder to Netlify.

## Included

- Cashier menu browsing, search, item notes, quantities, Pax number, discounts, cash change, QRIS display, order confirmation, and collision-free daily order IDs
- Owner-only menu, category, QRIS image, and staff role management
- Live Realtime sync of menu, categories, QRIS image, and orders across signed-in phones and tablets
- Searchable order history with expandable details, cashier attribution, and CSV export
- Date-filtered sales dashboard, stacked category revenue chart, menu counts, and searchable order log
