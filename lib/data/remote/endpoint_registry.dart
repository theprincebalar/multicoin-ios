class EndpointRegistry {
  EndpointRegistry._();

  static const String apiOrigin = "https://multicoin-api.genxappstudio.cloud";

  // Remote Ad & App Config
  static const String remoteAdConfig = "$apiOrigin/api/splash/config";

  // Account & Session
  static const String signIn = "$apiOrigin/api/login";
  static const String signUp = "$apiOrigin/api/register";
  static const String accountProfile = "$apiOrigin/api/get-profile";
  static const String editProfile = "$apiOrigin/api/update-profile";
  static const String registerPushToken = "$apiOrigin/api/user/fcm-token";
  static const String confirmAdFreePass = "$apiOrigin/api/user/verify-adfree";
  static const String signOut = "$apiOrigin/api/logout";
  static const String eraseAccount = "$apiOrigin/api/delete-account";

  // Cloud Mining Operations
  static const String dashboardOverview = "$apiOrigin/api/home";
  static const String cycleTelemetry = "$apiOrigin/api/mining/cycles";
  static const String initiateCycle = "$apiOrigin/api/mining/start";
  static const String activateRigPlan = "$apiOrigin/api/mining/purchase-plan";
  static const String unlockAsset = "$apiOrigin/api/mining/unlock-coin";
  static const String activateAutoMiner = "$apiOrigin/api/mining/activate-auto-miner";
  static const String triggerBoost = "$apiOrigin/api/boost/apply";
  static const String hardwareCatalog = "$apiOrigin/api/list-miners";
  static const String rigTierPlans = "$apiOrigin/api/mining-farm/plans";
  static const String ownedRigs = "$apiOrigin/api/get-my-mining-ring";

  // Asset Ledger & Rewards
  static const String submitWithdrawal = "$apiOrigin/api/wallet/withdraw";
  static const String ledgerHistory = "$apiOrigin/api/get-mining-history";
  static const String dailyRewardTrack = "$apiOrigin/api/streak/gifts";
  static const String claimDailyReward = "$apiOrigin/api/streak/open-gift";

  // Community & Support
  static const String topMiners = "$apiOrigin/api/leader-board";
  static const String supportTicket = "$apiOrigin/api/createContact";

  // Legal Pages
  static const String privacyDocUrl = "$apiOrigin/privacy_policy";
  static const String termsDocUrl = "$apiOrigin/terms_conditions";
}
