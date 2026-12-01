type Winner = {buyer:string;spend:string};
type BuyerAccount = {user_id:string;display_name:string | null};

export function labelWinners(winners: Winner[], accounts: BuyerAccount[]) {
  const profiles = new Map(accounts.map(account=>[account.user_id,account]));
  return winners.map(winner=>{
    const account = profiles.get(winner.buyer);
    return {
      ...winner,
      label:account?.display_name?.trim() || "Buyer " + winner.buyer,
      href:account ? "/admin/accounts/" + encodeURIComponent(winner.buyer) : null,
    };
  });
}
