# Bogʻcha toʻlovlari: setup guide

A website where each kindergarten has its own accounts. The app is fully in Uzbek (Latin script). It works in any browser on a phone or laptop.

**How accounts work**
- You sign up with email + password and create your kindergarten. You become the **admin** (rahbar).
- The app shows you an 8-character **join code** (Xodimlar tab). Your manager signs up on the same website, enters the code, and joins as **staff** (xodim).
- Both of you can add children and tick payments. Only the admin can delete children or remove staff.
- Every kindergarten only sees its own data. Other kindergartens can sign up on the same website and cannot see yours.

## Setup (about 15 minutes, no coding)

### 1. Create the database (Supabase, free to start)
1. Go to supabase.com, sign up, click **New project**. Pick a name, a database password (save it) and the region closest to you.
2. When the project is ready, open **SQL Editor → New query**.
3. Open `schema.sql` from this folder, copy everything, paste it, click **Run**. It should say "Success".
4. Go to **Authentication → Sign In / Providers → Email** and turn **off** "Confirm email" (otherwise every new user must click a link in their email first; you can leave it on if you prefer).
5. Go to **Project Settings → API**. Copy the **Project URL** and the **anon public** key.

### 2. Connect the website to the database
Open `config.js` in any text editor and paste the two values between the quotes. Save.

The anon key is meant to be public. The data is protected by the rules in `schema.sql`, not by hiding the key. Never put the `service_role` key in this file.

### 3. Put the website online
Easiest: **Netlify Drop** (app.netlify.com/drop). Drag the whole folder (or the zip) onto the page. You get a link like `something.netlify.app`. Cloudflare Pages and GitHub Pages also work. Later you can connect your own domain name.

### 4. Test
Open the link, sign up, create a kindergarten, add a child, tick a payment. Then open the link on another device, sign up with a second email, and join with the code.

## Before you sell it

- **Data protection law.** The app stores children's names, parents' names and phone numbers. Uzbekistan's personal data law has rules about consent and about where citizens' data may be stored, so ask a local lawyer. Supabase lets you choose a server region, but it may not have one inside Uzbekistan.
- **Privacy policy and terms.** You will need both, shown on the sign-up page.
- **Costs and limits.** Supabase's free plan has size limits and pauses inactive projects. For paying customers, use a paid plan and check that backups are enabled.
- **Not included yet:** password reset by email, paying you through the app (subscriptions), online payments from parents, SMS reminders, Russian/English language switch, and reports for printing. I can add any of these.
- **Accounts:** one email can belong to one kindergarten only.
