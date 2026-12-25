import type { Account } from "@/lib/types";
import {
  Button,
  Input,
  ResponsiveSelect,
  useAmountFormatting,
} from "@wealthfolio/ui";
import { useState } from "react";

import { loadSplit, saveSplit, splitDeposit } from "./deposit-split";
import { useHarrborFeature } from "./use-harrbor";

interface DepositSplitRowProps {
  /** Accounts that can take the deposit. */
  accounts: Account[];
  currency: string;
  /** Enters the part to invest as that account's deposit. */
  onUse: (accountId: string, amount: number) => void;
}

/**
 * Splits a monthly deposit into a part to invest and a part kept as cash for
 * dips. The part to invest becomes the account's deposit in the worksheet.
 */
export function DepositSplitRow(props: DepositSplitRowProps) {
  const isOn = useHarrborFeature("deposit_split");
  return isOn && props.accounts.length > 0 ? <SplitRow {...props} /> : null;
}

const number = (text: string) => {
  const value = Number(text.replace(/[,\s]/g, ""));
  return text.trim() && Number.isFinite(value) ? value : 0;
};

function SplitRow({ accounts, currency, onUse }: DepositSplitRowProps) {
  const { formatAmount, currencyFractionDigits } = useAmountFormatting();
  const [entered, setEntered] = useState(loadSplit);
  const [chosen, setChosen] = useState("");
  const accountId = accounts.some((a) => a.id === chosen)
    ? chosen
    : accounts[0].id;
  const { invest, keep } = splitDeposit(
    number(entered.amount),
    number(entered.keep),
    currencyFractionDigits(currency),
  );

  return (
    <div
      className="space-y-2 border-t px-4 py-3"
      data-testid="harrbor-deposit-split"
    >
      <div className="flex flex-wrap items-center gap-2 text-sm">
        <label htmlFor="harrbor-deposit" className="font-medium">
          Monthly deposit
        </label>
        <Input
          id="harrbor-deposit"
          inputMode="decimal"
          placeholder="0"
          value={entered.amount}
          onChange={(e) => setEntered({ ...entered, amount: e.target.value })}
          className="h-8 w-32 text-end"
        />
        <div className="flex shrink-0 items-center gap-2">
          <label htmlFor="harrbor-keep">keep</label>
          <Input
            id="harrbor-keep"
            inputMode="decimal"
            value={entered.keep}
            onChange={(e) => setEntered({ ...entered, keep: e.target.value })}
            className="h-8 w-14 text-end"
          />
          <span>% for dips</span>
        </div>
      </div>
      {invest + keep > 0 && (
        <div className="flex flex-wrap items-center gap-2 text-xs">
          <span className="text-muted-foreground">
            Invest {formatAmount(invest, currency)}, keep{" "}
            {formatAmount(keep, currency)} as cash
          </span>
          <div className="flex w-full flex-wrap items-center justify-end gap-2 sm:ms-auto sm:w-auto">
            {accounts.length > 1 && (
              <div className="min-w-0 flex-1 sm:flex-none">
                <ResponsiveSelect
                  aria-label="Account"
                  value={accountId}
                  onValueChange={setChosen}
                  options={accounts.map((a) => ({
                    value: a.id,
                    label: a.name,
                  }))}
                  sheetTitle="Account"
                />
              </div>
            )}
            <Button
              type="button"
              size="sm"
              className="shrink-0"
              variant="outline"
              disabled={invest <= 0}
              onClick={() => {
                saveSplit(entered);
                onUse(accountId, invest);
              }}
            >
              Use as deposit
            </Button>
          </div>
        </div>
      )}
    </div>
  );
}
