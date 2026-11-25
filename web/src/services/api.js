const API_BASE = import.meta.env.VITE_API_BASE_URL || 'http://127.0.0.1:8000/api'

async function request(path, { token, ...options } = {}) {
  const response = await fetch(`${API_BASE}${path}`, {
    ...options,
    headers: {
      ...(options.body ? { 'Content-Type': 'application/json' } : {}),
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
      ...options.headers,
    },
  })
  const result = await response.json().catch(() => ({}))
  if (!response.ok) {
    throw new Error(result.detail || 'Request failed')
  }
  return result
}

export function register(payload) {
  return request('/auth/register', { method: 'POST', body: JSON.stringify(payload) })
}

export function login(payload) {
  return request('/auth/login', { method: 'POST', body: JSON.stringify(payload) })
}

export function getCurrentUser(token) {
  return request('/auth/me', { token })
}

export function getTransactions(token) {
  return request('/transactions', { token })
}

export function addTransaction(token, transaction) {
  return request('/transactions', {
    token,
    method: 'POST',
    body: JSON.stringify(transaction),
  })
}

export function askAssistant(token, message) {
  return request('/assistant/ask', {
    token,
    method: 'POST',
    body: JSON.stringify({ message }),
  })
}
