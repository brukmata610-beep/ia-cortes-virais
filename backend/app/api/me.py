from fastapi import APIRouter, Depends

from app.core.security import AuthUser, get_current_user

router = APIRouter(tags=["auth"])


@router.get("/me", response_model=AuthUser)
async def me(user: AuthUser = Depends(get_current_user)) -> AuthUser:
    """Retorna o usuário dono do token enviado."""
    return user
