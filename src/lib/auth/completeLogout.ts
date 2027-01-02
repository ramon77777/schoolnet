// Do not publish a disconnected UI before the SDK has removed its session.
// Otherwise a navigation/reload may cancel the request or retain local tokens.
export async function completeLogout(options: {
  isDemo: boolean;
  signOut: () => Promise<{ error: unknown }>;
  clearLocal: () => void;
  goToLogin: () => void;
}) {
  if (!options.isDemo) {
    const { error } = await options.signOut();
    if (error) throw error;
  }
  options.clearLocal();
  options.goToLogin();
}
