/// The built-in USDT balance belongs to the Ethereum account.
/// Custom tokens use the same network accounts, but their list is local.
const recoveryNetworks =
    'Bitcoin, Ethereum, Solana, BNB Smart Chain and the XRP Ledger';
String walletRecovery(int? count) =>
    'The same ${count ?? "recovery"} words restore your accounts on $recoveryNetworks.';
const tokenRecovery =
    'This includes access to USDT and custom tokens. On a new phone, add custom tokens again to see them.';
