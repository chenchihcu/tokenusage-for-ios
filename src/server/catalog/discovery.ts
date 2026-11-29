import {
  isModelActiveForAgent,
  refreshOfficialCatalog,
  validateUpstreamUrl,
} from './officialMonitor';

export interface DiscoveredModel {
  id: string;
  name: string;
  provider: 'Cursor' | 'OpenAI' | 'Google' | 'Anthropic' | 'xAI';
  contextWindow: number;
  supportsLive: boolean;
  supportsThinking: boolean;
  thinkingBudgetMax?: number;
  costPerMInput: number;
  costPerMOutput: number;
  status: 'active';
  verifiedDate: string;
}

export { validateUpstreamUrl };

export function filterOutDeprecated(models: DiscoveredModel[]): DiscoveredModel[] {
  return models.filter(
    (m) => m.status === 'active' && isModelActiveForAgent(m.id, m.provider)
  );
}

export async function discoverLatestModels(_forceRefresh = false): Promise<DiscoveredModel[]> {
  const snapshot = await refreshOfficialCatalog({
    OPENAI_API_KEY: process.env.OPENAI_API_KEY,
    ANTHROPIC_API_KEY: process.env.ANTHROPIC_API_KEY,
    GEMINI_API_KEY: process.env.GEMINI_API_KEY,
    XAI_API_KEY: process.env.XAI_API_KEY,
  });

  return snapshot.models.map((m) => ({
    id: m.id,
    name: m.name,
    provider: m.provider,
    contextWindow: m.context_window,
    supportsLive: m.supports_live,
    supportsThinking: m.supports_thinking,
    thinkingBudgetMax: m.thinking_budget_max,
    costPerMInput: m.cost_per_m_input,
    costPerMOutput: m.cost_per_m_output,
    status: m.status,
    verifiedDate: m.verified_date,
  }));
}
