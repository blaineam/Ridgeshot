// App Review screenshot rig (games): writes the app's local StoreKit configuration plus the Player Won / Ultimate plans and the
// one-time Ultimate Lifetime. usage: node gen-pack-storekit.mjs <App.storekit> <bundleId> > out.storekit
// Prices are read at run time from the private prices file (MILLER_SUITE_PRICES); the output is a scratch file and is never committed.
import fs from 'node:fs';
const [base, bundle] = process.argv.slice(2);
const file = process.env.MILLER_SUITE_PRICES || `${process.env.HOME}/Documents/mine/Personal/Apps/_private/miller-suite-prices.json`;
const prices = JSON.parse(fs.readFileSync(file, 'utf8'));
const cfg = JSON.parse(fs.readFileSync(base, 'utf8'));
const loc = (n, d) => [{ description: d, displayName: n, locale: 'en_US' }];
let n = 200; const subs = [];
const plans = [['playerwon', 'Player Won', 2], ['ultimate', 'Ultimate', 1]];
for (const [tier, label, group] of plans) for (const [per, code] of [['monthly', 'P1M'], ['yearly', 'P1Y']]) {
  const s = { adHocOffers: [], codeOffers: [], displayPrice: prices[tier][per], familyShareable: false, groupNumber: group, internalID: String(++n),
    localizations: loc(`${label} ${per === 'monthly' ? 'monthly' : 'yearly'}`, tier === 'ultimate' ? 'Every app and game' : 'Every Player Won game'),
    productID: `${bundle}.suite.${tier}.${per}`, recurringSubscriptionPeriod: code, referenceName: `${tier} ${per}`, subscriptionGroupID: '21000001', type: 'RecurringSubscription', winbackOffers: [] };
  if (per === 'yearly') s.introductoryOffer = { internalID: String(++n), paymentMode: 'free', subscriptionPeriod: 'P1W' };
  subs.push(s);
}
cfg.subscriptionGroups = [{ id: '21000001', localizations: [], name: 'Miller Suite', subscriptions: subs }];
cfg.products.push({ displayPrice: prices.lifetime, familyShareable: false, internalID: String(++n), localizations: loc('Ultimate Lifetime', 'Unlocks every app and game for good'),
  productID: `${bundle}.suite.ultimate.lifetime`, referenceName: 'Ultimate Lifetime', type: 'NonConsumable' });
console.log(JSON.stringify(cfg, null, 2));
