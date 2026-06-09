export const flowNodeTypes = [
  'start',
  'elixir_code',
  'condition',
  'end',
  'http_request',
  'delay',
  'sub_flow',
  'for_each',
  'webhook_wait',
  'fail',
  'debug',
] as const;

export const flowNodeLabels = [
  'Start',
  'Prepare Greeting',
  'Route Mode',
  'Debug Context',
  'Health Check',
  'Tiny Delay',
  'Process Items',
  'Notify Sub-Flow',
  'End Success',
  'Wait For Approval',
  'End Wait',
  'Fail Fast',
];

export function notificationFlowDefinition() {
  return {
    version: '1.0',
    nodes: [
      {
        id: 'n1',
        type: 'start',
        position: { x: 60, y: 140 },
        data: {
          name: 'Notification Start',
          execution_mode: 'sync',
          payload_schema: [
            {
              name: 'message',
              type: 'string',
              required: true,
              constraints: { min_length: 1 },
            },
            {
              name: 'channel',
              type: 'string',
              required: false,
              constraints: {},
            },
          ],
        },
      },
      {
        id: 'n2',
        type: 'elixir_code',
        position: { x: 310, y: 140 },
        data: {
          name: 'Build Notification',
          code: [
            'channel = input["channel"] || "email"',
            'message = "Notification via #{channel}: #{input["message"]}"',
            'state = Map.put(state, "notification", message)',
            '{%{"message" => message, "channel" => channel}, state}',
          ].join('\n'),
          timeout_ms: 5000,
        },
      },
      {
        id: 'n3',
        type: 'end',
        position: { x: 560, y: 140 },
        data: {
          name: 'Notification End',
          response_schema: [
            {
              name: 'message',
              type: 'string',
              required: true,
              constraints: {},
            },
            {
              name: 'channel',
              type: 'string',
              required: true,
              constraints: {},
            },
          ],
        },
      },
    ],
    edges: [
      {
        id: 'e1',
        source: 'n1',
        source_port: 0,
        target: 'n2',
        target_port: 0,
      },
      {
        id: 'e2',
        source: 'n2',
        source_port: 0,
        target: 'n3',
        target_port: 0,
      },
    ],
  };
}

export function allNodeMatrixDefinition({
  baseUrl = 'http://127.0.0.1:4003',
  subFlowRef = '{{flow:notification}}',
}: {
  baseUrl?: string;
  subFlowRef?: string;
} = {}) {
  return {
    version: '1.0',
    nodes: [
      {
        id: 'n1',
        type: 'start',
        position: { x: 60, y: 300 },
        data: {
          name: 'Start',
          execution_mode: 'sync',
          payload_schema: [
            {
              name: 'name',
              type: 'string',
              required: true,
              constraints: { min_length: 1 },
            },
            {
              name: 'mode',
              type: 'string',
              required: true,
              constraints: { enum: ['success', 'wait', 'fail'] },
            },
            {
              name: 'items',
              type: 'array',
              required: false,
              constraints: { item_type: 'string' },
            },
          ],
          state_schema: [
            {
              name: 'greeting',
              type: 'string',
              required: false,
              constraints: {},
              initial_value: '',
            },
            {
              name: 'items',
              type: 'array',
              required: false,
              constraints: { item_type: 'string' },
              initial_value: [],
            },
            {
              name: 'processed_items',
              type: 'array',
              required: false,
              constraints: { item_type: 'string' },
              initial_value: [],
            },
            {
              name: 'debug_info',
              type: 'object',
              required: false,
              constraints: {},
              initial_value: {},
            },
            {
              name: 'sub_flow_result',
              type: 'object',
              required: false,
              constraints: {},
              initial_value: {},
            },
          ],
        },
      },
      {
        id: 'n2',
        type: 'elixir_code',
        position: { x: 300, y: 300 },
        data: {
          name: 'Prepare Greeting',
          code: [
            'greeting = "Hello, #{input["name"]}!"',
            'items = input["items"] || []',
            'new_state =',
            '  state',
            '  |> Map.put("greeting", greeting)',
            '  |> Map.put("items", items)',
            '{input, new_state}',
          ].join('\n'),
          timeout_ms: 5000,
        },
      },
      {
        id: 'n3',
        type: 'condition',
        position: { x: 540, y: 300 },
        data: {
          name: 'Route Mode',
          expression: [
            'case input["mode"] do',
            '  "wait" -> 1',
            '  "fail" -> 2',
            '  _ -> 0',
            'end',
          ].join('\n'),
          branch_labels: {
            '0': 'success',
            '1': 'wait',
            '2': 'fail',
          },
        },
      },
      {
        id: 'n4',
        type: 'debug',
        position: { x: 790, y: 120 },
        data: {
          name: 'Debug Context',
          expression: '%{mode: input["mode"], greeting: state["greeting"]}',
          log_level: 'info',
          state_key: 'debug_info',
          timeout_ms: 5000,
        },
      },
      {
        id: 'n5',
        type: 'http_request',
        position: { x: 1030, y: 120 },
        data: {
          name: 'Health Check',
          method: 'GET',
          url: `${baseUrl}/health/startup`,
          headers: {},
          body_template: '',
          timeout_ms: 5000,
          max_retries: 1,
          expected_status: [200],
        },
      },
      {
        id: 'n6',
        type: 'delay',
        position: { x: 1270, y: 120 },
        data: {
          name: 'Tiny Delay',
          duration_ms: 1,
          max_duration_ms: 100,
        },
      },
      {
        id: 'n7',
        type: 'for_each',
        position: { x: 1510, y: 120 },
        data: {
          name: 'Process Items',
          source_expression: 'Map.get(state, "items", input["items"] || [])',
          body_code: 'String.upcase(item)',
          item_variable: 'item',
          accumulator: 'processed_items',
          batch_size: 2,
          timeout_ms: 5000,
        },
      },
      {
        id: 'n8',
        type: 'sub_flow',
        position: { x: 1750, y: 120 },
        data: {
          name: 'Notify Sub-Flow',
          flow_id: subFlowRef,
          input_mapping: {
            message: 'state["greeting"]',
            channel: '"email"',
          },
          timeout_ms: 10000,
        },
      },
      {
        id: 'n9',
        type: 'end',
        position: { x: 1990, y: 120 },
        data: {
          name: 'End Success',
          response_schema: [
            {
              name: 'greeting',
              type: 'string',
              required: true,
              constraints: {},
            },
            {
              name: 'processed_items',
              type: 'array',
              required: false,
              constraints: { item_type: 'string' },
            },
            {
              name: 'notification',
              type: 'object',
              required: false,
              constraints: {},
            },
            {
              name: 'debug_info',
              type: 'object',
              required: false,
              constraints: {},
            },
          ],
          response_mapping: [
            { response_field: 'greeting', state_variable: 'greeting' },
            {
              response_field: 'processed_items',
              state_variable: 'processed_items',
            },
            { response_field: 'notification', state_variable: 'sub_flow_result' },
            { response_field: 'debug_info', state_variable: 'debug_info' },
          ],
        },
      },
      {
        id: 'n10',
        type: 'webhook_wait',
        position: { x: 790, y: 380 },
        data: {
          name: 'Wait For Approval',
          event_type: 'approval',
          timeout_ms: 3600000,
        },
      },
      {
        id: 'n11',
        type: 'end',
        position: { x: 1030, y: 380 },
        data: {
          name: 'End Wait',
        },
      },
      {
        id: 'n12',
        type: 'fail',
        position: { x: 790, y: 560 },
        data: {
          name: 'Fail Fast',
          message: '"Flow failed intentionally for #{input["name"]}"',
          include_state: false,
        },
      },
    ],
    edges: [
      {
        id: 'e1',
        source: 'n1',
        source_port: 0,
        target: 'n2',
        target_port: 0,
      },
      {
        id: 'e2',
        source: 'n2',
        source_port: 0,
        target: 'n3',
        target_port: 0,
      },
      {
        id: 'e3',
        source: 'n3',
        source_port: 0,
        target: 'n4',
        target_port: 0,
      },
      {
        id: 'e4',
        source: 'n4',
        source_port: 0,
        target: 'n5',
        target_port: 0,
      },
      {
        id: 'e5',
        source: 'n5',
        source_port: 0,
        target: 'n6',
        target_port: 0,
      },
      {
        id: 'e6',
        source: 'n6',
        source_port: 0,
        target: 'n7',
        target_port: 0,
      },
      {
        id: 'e7',
        source: 'n7',
        source_port: 0,
        target: 'n8',
        target_port: 0,
      },
      {
        id: 'e8',
        source: 'n8',
        source_port: 0,
        target: 'n9',
        target_port: 0,
      },
      {
        id: 'e9',
        source: 'n3',
        source_port: 1,
        target: 'n10',
        target_port: 0,
      },
      {
        id: 'e10',
        source: 'n10',
        source_port: 0,
        target: 'n11',
        target_port: 0,
      },
      {
        id: 'e11',
        source: 'n3',
        source_port: 2,
        target: 'n12',
        target_port: 0,
      },
    ],
  };
}
