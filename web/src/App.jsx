import { useEffect, useMemo, useState } from 'react'
import { Wallet, TrendingUp, TrendingDown, Plus, Sparkles, RefreshCw, ArrowUpRight } from 'lucide-react'
import { getTransactions, addTransaction, askAssistant, getCurrentUser, login, register } from './services/api'

const money = value => new Intl.NumberFormat('en-IN', { style: 'currency', currency: 'INR', maximumFractionDigits: 0 }).format(value)

export default function App() {
  const [session, setSession] = useState(null)
  const [checking, setChecking] = useState(true)

  useEffect(() => {
    const token = sessionStorage.getItem('access_token')
    if (!token) {
      setChecking(false)
      return
    }
    getCurrentUser(token)
      .then(user => setSession({ token, user }))
      .catch(() => sessionStorage.removeItem('access_token'))
      .finally(() => setChecking(false))
  }, [])

  function signOut() {
    sessionStorage.removeItem('access_token')
    setSession(null)
  }

  if (checking) return <div className="auth-page"><p>Checking your session…</p></div>
  if (!session) {
    return <AuthScreen onAuthenticated={auth => {
      sessionStorage.setItem('access_token', auth.access_token)
      setSession({ token: auth.access_token, user: auth.user })
    }} />
  }
  return <Dashboard session={session} onSignOut={signOut} />
}

function AuthScreen({ onAuthenticated }) {
  const [mode, setMode] = useState('login')
  const [name, setName] = useState('')
  const [email, setEmail] = useState('')
  const [password, setPassword] = useState('')
  const [error, setError] = useState('')
  const [busy, setBusy] = useState(false)

  async function submit(event) {
    event.preventDefault()
    setBusy(true)
    setError('')
    try {
      const authenticate = mode === 'login' ? login : register
      const payload = mode === 'login' ? { email, password } : { name, email, password }
      onAuthenticated(await authenticate(payload))
    } catch (requestError) {
      setError(requestError.message)
    } finally {
      setBusy(false)
    }
  }

  return <main className="auth-page">
    <form className="auth-card" onSubmit={submit}>
      <div className="brand-icon"><Wallet size={21}/></div>
      <h1>{mode === 'login' ? 'Welcome back' : 'Create your account'}</h1>
      <p>Sign in to access your private finance workspace.</p>
      {mode === 'register' && <label>Name<input required maxLength="100" autoComplete="name" value={name} onChange={event => setName(event.target.value)} /></label>}
      <label>Email<input required type="email" autoComplete="email" value={email} onChange={event => setEmail(event.target.value)} /></label>
      <label>Password<input required type="password" minLength={mode === 'register' ? 8 : 1} maxLength="128" autoComplete={mode === 'login' ? 'current-password' : 'new-password'} value={password} onChange={event => setPassword(event.target.value)} /></label>
      {mode === 'register' && <small>Use at least 8 characters.</small>}
      {error && <div className="auth-error" role="alert">{error}</div>}
      <button className="auth-submit" disabled={busy}>{busy ? 'Please wait…' : mode === 'login' ? 'Sign in' : 'Create account'}</button>
      <button className="auth-switch" type="button" onClick={() => { setError(''); setMode(mode === 'login' ? 'register' : 'login') }}>
        {mode === 'login' ? 'New here? Create an account' : 'Already registered? Sign in'}
      </button>
    </form>
  </main>
}

function Dashboard({ session, onSignOut }) {
  const { token, user } = session
  const [transactions, setTransactions] = useState([])
  const [status, setStatus] = useState('Loading')
  const [description, setDescription] = useState('')
  const [amount, setAmount] = useState('')
  const [type, setType] = useState('expense')
  const [question, setQuestion] = useState('')
  const [answer, setAnswer] = useState('Ask about your recorded expenses to get started.')
  const [busy, setBusy] = useState(false)

  async function refresh() {
    try { setTransactions(await getTransactions(token)); setStatus('Connected') }
    catch (error) {
      if (error.message.includes('authentication') || error.message.includes('credentials')) onSignOut()
      setStatus('Backend offline')
    }
  }
  useEffect(() => { refresh() }, [token])

  const totals = useMemo(() => transactions.reduce((acc, t) => {
    acc[t.type] = (acc[t.type] || 0) + Number(t.amount)
    return acc
  }, {}), [transactions])
  const balance = (totals.income || 0) - (totals.expense || 0)

  async function submitTransaction(e) {
    e.preventDefault()
    if (!description.trim() || Number(amount) <= 0) return
    setBusy(true)
    try {
      await addTransaction(token, { date: new Date().toISOString().slice(0, 10), description, amount: Number(amount), type, category: 'Uncategorized' })
      setDescription(''); setAmount(''); await refresh()
    } catch (error) { alert(error.message) }
    finally { setBusy(false) }
  }

  async function submitQuestion(e) {
    e.preventDefault()
    if (!question.trim()) return
    setBusy(true)
    try { const result = await askAssistant(token, question); setAnswer(result.response) }
    catch (error) { setAnswer(error.message) }
    finally { setBusy(false) }
  }

  return <div className="app-shell">
    <aside className="sidebar">
      <div className="brand"><div className="brand-icon"><Wallet size={21}/></div><div><strong>FinPilot</strong><span>AGENTIC FINANCE</span></div></div>
      <div className="nav-label">WORKSPACE</div>
      <div className="nav-item active">▦ <span>Overview</span></div>
      <div className="nav-item">↗ <span>Transactions</span></div>
      <div className="nav-item">◷ <span>Budgets</span></div>
      <div className="nav-item">◎ <span>Savings goals</span></div>
      <div className="nav-label second">INTELLIGENCE</div>
      <div className="nav-item">✧ <span>AI assistant</span></div>
      <div className="sidebar-bottom"><div className="avatar">{user.name.slice(0, 1).toUpperCase()}</div><div className="account-label"><strong>{user.name}</strong><span>{user.email}</span></div><button className="logout-btn" onClick={onSignOut}>Log out</button></div>
    </aside>

    <main className="main">
      <header className="topbar"><div><span className="eyebrow">PERSONAL FINANCE / OVERVIEW</span><h1>Good day <span>✦</span></h1><p>Here's your financial snapshot.</p></div><div className="top-actions"><span className={`connection ${status === 'Connected' ? 'online' : ''}`}><i/> {status}</span><button className="icon-btn" onClick={refresh} title="Refresh"><RefreshCw size={17}/></button><div className="avatar">U</div></div></header>

      <section className="summary-grid">
        <article className="metric-card balance-card"><div className="metric-top"><span>Total balance</span><Wallet size={18}/></div><strong>{money(balance)}</strong><small>Income minus recorded expenses</small><div className="card-glow"/></article>
        <article className="metric-card"><div className="metric-top"><span>Total income</span><span className="metric-icon green"><TrendingUp size={18}/></span></div><strong>{money(totals.income || 0)}</strong><small>Recorded income</small></article>
        <article className="metric-card"><div className="metric-top"><span>Total expenses</span><span className="metric-icon orange"><TrendingDown size={18}/></span></div><strong>{money(totals.expense || 0)}</strong><small>Recorded expenses</small></article>
      </section>

      <section className="content-grid">
        <article className="panel transactions-panel">
          <div className="panel-heading"><div><h2>Recent transactions</h2><p>Your latest recorded activity</p></div><button className="text-btn" onClick={refresh}>Refresh <ArrowUpRight size={14}/></button></div>
          <form className="entry-form" onSubmit={submitTransaction}>
            <input value={description} onChange={e=>setDescription(e.target.value)} placeholder="Transaction description" aria-label="Description"/>
            <input value={amount} onChange={e=>setAmount(e.target.value)} type="number" min="1" placeholder="Amount ₹" aria-label="Amount"/>
            <select value={type} onChange={e=>setType(e.target.value)}><option value="expense">Expense</option><option value="income">Income</option></select>
            <button className="primary-btn" disabled={busy}><Plus size={16}/> Add</button>
          </form>
          <div className="transaction-list">
            {transactions.map(t=><div className="transaction" key={t.id}><div className="transaction-symbol">{t.type === 'income' ? '↙' : '↗'}</div><div className="transaction-info"><strong>{t.description}</strong><span>{t.category || 'Uncategorized'} · {t.date}</span></div><strong className={t.type === 'income' ? 'positive' : ''}>{t.type === 'income' ? '+' : '−'}{money(t.amount)}</strong></div>)}
            {!transactions.length && <p className="empty">No transactions yet. Add your first transaction above.</p>}
          </div>
        </article>

        <article className="panel assistant-panel">
          <div className="assistant-heading"><div className="sparkle"><Sparkles size={19}/></div><div><h2>Finance copilot</h2><p>Multi-agent assistant preview</p></div><span className="beta">BETA</span></div>
          <div className="assistant-message"><span className="assistant-dot"><Sparkles size={14}/></span><p>{answer}</p></div>
          <form className="chat-form" onSubmit={submitQuestion}><input value={question} onChange={e=>setQuestion(e.target.value)} placeholder="Ask about your spending..."/><button disabled={busy}>↑</button></form>
          <div className="suggestions"><span>Try asking</span><button onClick={()=>setQuestion('How much have I spent?')}>How much have I spent?</button><button onClick={()=>setQuestion('Summarize my finances')}>Summarize my finances</button></div>
        </article>
      </section>
      <footer>FinPilot · Development starter · Sample data only · Not financial advice</footer>
    </main>
  </div>
}
