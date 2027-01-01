export type ContactDetails = {
  item_type: string;
  value: string;
  href: string | null;
};

export function isExampleContact(item: ContactDetails): boolean {
  if (item.item_type === "email") {
    return /@[^\s/?]*\.example(?:[/?]|$)/i.test(item.value.trim()) ||
      /@[^\s/?]*\.example(?:[/?]|$)/i.test(item.href ?? "");
  }
  if (item.item_type === "phone") {
    const digits = item.value.replace(/\D/g, "");
    return /^(?:225)?0{6,}$/.test(digits);
  }
  return false;
}

export function getContactHref(item: ContactDetails): string | null {
  const value = item.value.trim();
  if (isExampleContact(item) || !value || value.toLowerCase() === "à renseigner") return null;
  const manual = item.href?.trim();
  if (manual) return manual;
  if (item.item_type === "email") return `mailto:${value}`;
  if (item.item_type === "phone") {
    const phone = value.replace(/[^\d+]/g, "");
    return phone ? `tel:${phone}` : null;
  }
  return null;
}
