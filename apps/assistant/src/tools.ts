// Which Home Assistant tools the assistant may use.
//
// The tools come from ha-mcp (the "HA-MCP Server" integration in Home Assistant). On the read server (`ha`, the
// `/readonly` endpoint) READ_TOOLS are approved without asking and BLOCKED_TOOLS are removed from the model's context.
// Stage 3 adds the write server (`haw`, the full endpoint): of it, only the four changing tools of `changes.ts` stay in
// the context, and every call to them becomes a proposal behind an approval button (agent.ts, proposals.ts). Any other
// tool (a new ha-mcp version may add some) is refused. Deleting stays forbidden.

import { WRITE_TOOLS } from './changes.js';

/** Name of the MCP server in the agent configuration; tools appear as `mcp__ha__<tool>`. */
export const HA_SERVER = 'ha';

export const mcpName = (tool: string): string => `mcp__${HA_SERVER}__${tool}`;

/** Name of the write server (stage 3, full ha-mcp endpoint); its tools appear as `mcp__haw__<tool>`. */
export const WRITE_SERVER = 'haw';

/** Tools that only read. Approved automatically. */
export const READ_TOOLS = [
  'ha_get_overview',
  'ha_search',
  'ha_get_state',
  'ha_get_entity',
  'ha_get_device',
  'ha_get_history',
  'ha_get_logs',
  'ha_get_automation_traces',
  'ha_config_get_automation',
  'ha_config_get_script',
  'ha_config_get_scene',
  'ha_config_list_helpers',
  'ha_config_list_groups',
  'ha_config_get_label',
  'ha_config_get_category',
  'ha_config_get_calendar_events',
  'ha_get_todo',
  'ha_get_zone',
  'ha_list_floors_areas',
  'ha_list_services',
  'ha_get_system_health',
  'ha_get_operation_status',
  'ha_eval_template',
  'ha_get_skill_guide',
] as const;

/**
 * Tools that change something, or read things the family chat should not see (files, YAML, integration options,
 * camera images, dashboards, apps). Removed from the model's context.
 */
export const BLOCKED_TOOLS = [
  // changes
  'ha_bulk_control',
  'ha_call_assist', // a sentence to Home Assistant's own assistant, which can switch things
  'ha_call_event',
  'ha_call_service',
  'ha_config_delete_dashboard',
  'ha_config_delete_dashboard_resource',
  'ha_config_remove_automation',
  'ha_config_remove_calendar_event',
  'ha_config_remove_category',
  'ha_config_remove_group',
  'ha_config_remove_label',
  'ha_config_remove_scene',
  'ha_config_remove_script',
  'ha_config_set_automation',
  'ha_config_set_calendar_event',
  'ha_config_set_category',
  'ha_config_set_dashboard',
  'ha_config_set_dashboard_resource',
  'ha_config_set_group',
  'ha_config_set_helper',
  'ha_config_set_label',
  'ha_config_set_scene',
  'ha_config_set_script',
  'ha_config_set_yaml',
  'ha_delete_file',
  'ha_manage_app',
  'ha_manage_backup',
  'ha_manage_blueprints',
  'ha_manage_energy_prefs',
  'ha_manage_hacs',
  'ha_manage_logs',
  'ha_manage_pipeline',
  'ha_manage_radio',
  'ha_manage_theme',
  'ha_manage_updates',
  'ha_reload_core',
  'ha_remove_area_or_floor',
  'ha_remove_device',
  'ha_remove_entity',
  'ha_remove_helpers_integrations',
  'ha_remove_todo_item',
  'ha_remove_zone',
  'ha_report_issue',
  'ha_restart',
  'ha_set_area_or_floor',
  'ha_set_device',
  'ha_set_entity',
  'ha_set_integration',
  'ha_set_todo_item',
  'ha_set_zone',
  'ha_write_file',
  // reads kept out of the family chat
  'ha_config_get_dashboard',
  'ha_config_get_yaml',
  'ha_config_list_dashboard_resources',
  'ha_get_app',
  'ha_get_camera_image',
  'ha_get_hacs_info',
  'ha_get_integration',
  'ha_list_files',
  'ha_read_file',
] as const;

/** Allow-list for the SDK: these calls run without asking. */
export const allowedTools = (): string[] => READ_TOOLS.map(mcpName);

/** Deny-list for the SDK: bare names remove the tools from the model's context. */
export const disallowedTools = (): string[] => BLOCKED_TOOLS.map(mcpName);

/**
 * Deny-list for the write server: every tool we know except the four changing ones. Reads go through the read server,
 * so the model has one way to read and one way to propose.
 */
export const writeServerDisallowed = (): string[] =>
  [...READ_TOOLS, ...BLOCKED_TOOLS]
    .filter((t) => !(WRITE_TOOLS as readonly string[]).includes(t))
    .map((t) => `mcp__${WRITE_SERVER}__${t}`);

const READ_SET = new Set<string>(allowedTools());

export type Decision = { behavior: 'allow'; updatedInput: Record<string, unknown> } | { behavior: 'deny'; message: string };

/**
 * Last line of defence, called by the SDK for every call that no allow or deny rule settled. In stage 1 that is
 * only a tool we do not know: refuse it.
 */
export function decide(toolName: string, input: Record<string, unknown>): Decision {
  if (READ_SET.has(toolName)) return { behavior: 'allow', updatedInput: input };
  return {
    behavior: 'deny',
    message:
      'Dieses Werkzeug ist für den Familien-Chat nicht freigegeben. In dieser Ausbaustufe darf nur gelesen werden. ' +
      'Beschreibe stattdessen, was man ändern müsste.',
  };
}
